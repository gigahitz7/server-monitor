#!/bin/bash
# 서버와 애플리케이션의 상태를 한 번 점검하고 결과를 한 줄로 남긴다.
# agent-admin 계정이 손으로 실행하거나 cron이 1분마다 실행한다.
#
# 종료 코드: 0 = 점검을 끝냄(경고가 있을 수 있음), 1 = 앱이 멈췄거나 결과를 기록할 수 없음

# ---------------------------------------------------------------
# 1. 경로와 값
#    cron은 로그인 셸의 환경 변수를 물려받지 않으므로 PATH까지 여기서 정한다.
# ---------------------------------------------------------------
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C                             # 명령 출력의 언어와 소수점 표기를 고정한다
umask 007                                   # 새 로그 파일은 소유자와 그룹만 읽고 쓴다

AGENT_HOME="/home/agent-admin/agent-app"
AGENT_USER="agent-admin"
APP_PATTERN="^$AGENT_HOME/agent-app-linux-" # 전체 명령줄의 앞부분과 비교한다
LOG_FILE="/var/log/agent-app/monitor.log"
WARN_FILE="/var/log/agent-app/monitor-warn.log"
LOCK_FILE="/var/log/agent-app/.monitor.lock"
PORT="15034"
CPU_LIMIT="20"
MEM_LIMIT="10"
DISK_LIMIT="80"
LOG_MAX_BYTES="${LOG_MAX_BYTES:-10485760}"  # 10MB. 시험할 때만 환경 변수로 작게 바꾼다
LOG_MAX_FILES="10"                          # 지금 쓰는 파일까지 포함한 개수

PID=""
CPU=""
MEM=""
DISK=""

# ---------------------------------------------------------------
# 2. 함수
# ---------------------------------------------------------------
warn() {                                    # 콘솔과 경고 파일에 함께 남긴다
    echo "[WARNING] $1"
    rotate "$WARN_FILE"
    printf '[%s] [WARNING] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$WARN_FILE"
}

fail() {                                    # 더 점검할 수 없는 상태. 1로 끝낸다
    echo "[ERROR] $1" >&2
    rotate "$WARN_FILE"
    printf '[%s] [ERROR] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$WARN_FILE"
    exit 1
}

rotate() {                                  # 파일이 한도에 닿았으면 번호를 하나씩 뒤로 민다
    local file="$1" size n
    size=$(stat -c %s "$file" 2>/dev/null || echo 0)
    [ "$size" -lt "$LOG_MAX_BYTES" ] && return 0
    n=$((LOG_MAX_FILES - 1))
    rm -f "$file.$n"
    while [ "$n" -gt 1 ]; do
        [ -f "$file.$((n - 1))" ] && mv "$file.$((n - 1))" "$file.$n"
        n=$((n - 1))
    done
    mv "$file" "$file.1"
}

check_process() {                           # 가장 먼저 시작한 본 프로세스의 번호를 쓴다
    PID=$(pgrep -o -u "$AGENT_USER" -f "$APP_PATTERN")
}

check_port() {
    ss -tlnH "sport = :$PORT" | grep -q LISTEN
}

check_firewall() {                          # sudoers에 허용된 명령 하나만 쓴다
    sudo -n /usr/sbin/ufw status 2>/dev/null | grep -q '^Status: active'
}

collect_usage() {
    local a b
    a=$(grep '^cpu ' /proc/stat); sleep 1; b=$(grep '^cpu ' /proc/stat)
    # /proc/stat의 칸: user nice system idle iowait irq softirq steal
    CPU=$(printf '%s\n%s\n' "$a" "$b" | awk '
        { total = 0; for (i = 2; i <= 9; i++) total += $i; idle = $5 + $6 }
        NR == 1 { t = total; d = idle }
        END {
            span = total - t; busy = span - (idle - d)
            printf "%.1f", (span > 0 ? 100 * busy / span : 0)   # 괄호가 없으면 awk가 > 를 파일 쓰기로 읽는다
        }')
    MEM=$(awk '/^MemTotal:/ { t = $2 } /^MemAvailable:/ { a = $2 }
        END { printf "%.1f", 100 * (t - a) / t }' /proc/meminfo)
    DISK=$(df -P / | awk 'NR == 2 { sub("%", "", $5); print $5 }')
    # 하나라도 숫자가 아니면 빈칸을 기록하지 않고 실패로 알린다
    [[ "$CPU $MEM $DISK" =~ ^[0-9.]+\ [0-9.]+\ [0-9]+$ ]]
}

over() {                                    # over 값 한도 → 값이 한도를 넘으면 참. 소수도 비교한다
    awk -v v="$1" -v l="$2" 'BEGIN { exit !(v + 0 > l + 0) }'
}

# ---------------------------------------------------------------
# 3. 점검
# ---------------------------------------------------------------
# 손으로 실행한 것과 cron이 겹쳐도 로그를 동시에 밀지 않도록 차례를 기다린다
exec 9> "$LOCK_FILE" || { echo "[ERROR] 로그 디렉토리에 쓸 수 없습니다: $LOCK_FILE" >&2; exit 1; }
flock -w 20 9 || fail "앞서 실행한 점검이 끝나지 않았습니다"

check_process || fail "process: 애플리케이션 프로세스가 없습니다 ($APP_PATTERN)"
check_port    || fail "port: $PORT 포트가 리슨 상태가 아닙니다 (PID:$PID)"

check_firewall || warn "firewall: 방화벽이 꺼져 있거나 상태를 확인할 수 없습니다"

collect_usage || fail "usage: 사용률을 구하지 못했습니다 (CPU:$CPU MEM:$MEM DISK:$DISK)"
over "$CPU"  "$CPU_LIMIT"  && warn "CPU 사용률 ${CPU}% (기준 ${CPU_LIMIT}%)"
over "$MEM"  "$MEM_LIMIT"  && warn "메모리 사용률 ${MEM}% (기준 ${MEM_LIMIT}%)"
over "$DISK" "$DISK_LIMIT" && warn "디스크 사용률 ${DISK}% (기준 ${DISK_LIMIT}%)"

# ---------------------------------------------------------------
# 4. 기록
# ---------------------------------------------------------------
rotate "$LOG_FILE"
printf '[%s] PID:%s CPU:%s%% MEM:%s%% DISK_USED:%s%%\n' \
    "$(date '+%Y-%m-%d %H:%M:%S')" "$PID" "$CPU" "$MEM" "$DISK" >> "$LOG_FILE" \
    || fail "log: $LOG_FILE 에 쓸 수 없습니다"

exit 0
