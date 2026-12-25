#!/bin/bash
# monitor.log를 읽어 평균·최대·최소·기록 수를 보여 준다. 로그는 고치지 않는다.
# 사용법: monitor-report.sh ["시작 시각"] ["끝 시각"]     시각은 'YYYY-MM-DD HH:MM' 또는 'YYYY-MM-DD'
export PATH=/usr/bin:/bin LC_ALL=C
LOG_FILE="${LOG_FILE:-/var/log/agent-app/monitor.log}"
FROM="${1:-0000}"; TO="${2:-9999}"
for t in "$1" "$2"; do
    if [ -n "$t" ] && ! [[ "$t" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}(\ [0-9]{2}:[0-9]{2}(:[0-9]{2})?)?$ ]]; then
        echo "시각은 'YYYY-MM-DD HH:MM' 꼴로 적습니다: $t" >&2; exit 2
    fi
done

# 밀려난 파일(.9 → .1)부터 지금 파일까지 시간 순서로 읽는다
files=()
for n in 9 8 7 6 5 4 3 2 1; do [ -r "$LOG_FILE.$n" ] && files+=("$LOG_FILE.$n"); done
[ -r "$LOG_FILE" ] && files+=("$LOG_FILE")
if [ "${#files[@]}" -eq 0 ]; then echo "읽을 수 있는 로그가 없습니다: $LOG_FILE" >&2; exit 1; fi

awk -v from="$FROM" -v to="$TO" '
    # 형식이 맞는 줄만 센다
    !/^\[[0-9-]+ [0-9:]+\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9.]+%$/ { bad++; next }
    {
        when = substr($0, 2, 19)
        # 끝 시각은 적은 자리까지만 비교해서 그 분(또는 그날) 전체를 포함한다
        if (when < from || substr(when, 1, length(to)) > to) next
        split($4, c, /[:%]/); split($5, m, /[:%]/); split($6, d, /[:%]/)
        v[1] = c[2] + 0; v[2] = m[2] + 0; v[3] = d[2] + 0
        n++; if (n == 1) first = when; last = when
        for (i = 1; i <= 3; i++) {
            sum[i] += v[i]
            if (n == 1 || v[i] > max[i]) { max[i] = v[i]; at[i] = when }
            if (n == 1 || v[i] < min[i]) min[i] = v[i]
        }
    }
    END {
        if (bad) printf "형식이 다른 줄 %d개는 뺐습니다\n", bad
        if (!n) { print "조건에 맞는 기록이 없습니다"; exit 1 }
        printf "기간   : %s ~ %s\n기록 수: %d\n\n", first, last, n
        printf "%-6s %8s %8s %8s   %s\n", "", "AVG", "MAX", "MIN", "MAX AT"
        split("CPU MEM DISK", name, " ")
        for (i = 1; i <= 3; i++)
            printf "%-6s %7.1f%% %7.1f%% %7.1f%%   %s\n", name[i], sum[i] / n, max[i], min[i], at[i]
    }' "${files[@]}"
