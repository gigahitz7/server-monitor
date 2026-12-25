# 자동 점검 수행 기록

Ubuntu 24.04 실습 서버에서 실행한 출력 원문입니다. `learner$`는 sudo를 쓸 수 있는 일반 계정입니다. 점검 스크립트는 모두 `agent-admin` 계정으로 실행했습니다.

## 1. 서버 준비

제공된 `setup.sh`로 계정, 디렉토리, 방화벽, 애플리케이션을 준비했습니다.

```text
learner$ sudo bash /opt/provided/setup.sh
[1/7] 필요한 패키지
[2/7] 그룹 2개와 계정 3개
[3/7] 기준 디렉토리와 권한
[4/7] 시험 키 파일과 환경 변수 4종
[5/7] 실행 파일 복사
[6/7] 방화벽 (UFW)
Status: active
[6.5/7] cron 서비스
[7/7] 애플리케이션 실행 (agent-admin)
  포트 15034 리슨 중. 실행 로그: /tmp/agent-app.log
준비 끝. 새 셸을 열면 환경 변수 4종이 읽힌다. 확인: id agent-admin / env | grep AGENT_ / tail -3 /tmp/agent-app.log
learner$ . /etc/profile.d/agent-env.sh
learner$ grep -E 'OK|READY' /tmp/agent-app.log
[1/5] Checking User Account               [OK]
[2/5] Verifying Environment Variables     [OK]
[3/5] Checking Required Files             [OK]
[4/5] Checking Port Availability          [OK]
[5/5] Verifying Log Permission            [OK]
Agent READY
learner$ ps -u agent-admin -o user:12,pid,ppid,comm,args
USER             PID    PPID COMMAND         COMMAND
agent-admin      302     301 agent-app-linux /home/agent-admin/agent-app/agent-app-linux-x86
agent-admin      303     302 agent-app-linux /home/agent-admin/agent-app/agent-app-linux-x86
```

`comm`(프로세스 이름) 칸이 `agent-app-linux`로 잘려 있습니다. 커널이 이름을 15글자까지만 저장하기 때문이고, 그래서 이름만으로 찾으면 실패합니다.

```text
learner$ pgrep agent-app-linux-x86; echo "이름으로 찾기: 종료 코드 $?"
pgrep: pattern that searches for process name longer than 15 characters will result in zero matches
Try `pgrep -f' option to match against the complete command line.
이름으로 찾기: 종료 코드 1
learner$ pgrep -f agent-app-linux-x86; echo "명령줄 전체로 찾기: 종료 코드 $?"
299
301
302
303
명령줄 전체로 찾기: 종료 코드 0
learner$ pgrep -o -u agent-admin -f "^$AGENT_HOME/agent-app-linux-"; echo "계정과 앞부분까지 맞춰 찾기: 종료 코드 $?"
302
계정과 앞부분까지 맞춰 찾기: 종료 코드 0
```

`-f`만 쓰면 이름에 같은 글자가 든 다른 명령도 걸릴 수 있습니다. 그래서 스크립트는 계정(`-u`)과 명령줄의 앞부분(`^`)까지 맞추고, 둘 중 먼저 뜬 본 프로세스(`-o`)만 고릅니다.

## 2. 스크립트 배치 (요구사항 1)

```text
learner$ sudo install -d -o agent-dev -g agent-core -m 750 $AGENT_HOME/bin
learner$ sudo install -o agent-dev -g agent-core -m 750 /opt/repo/bin/*.sh $AGENT_HOME/bin/
learner$ sudo ls -l $AGENT_HOME/bin
total 16
-rwxr-x--- 1 agent-dev agent-core 2292 Dec 25 17:08 log-retention.sh
-rwxr-x--- 1 agent-dev agent-core 2193 Dec 25 17:08 monitor-report.sh
-rwxr-x--- 1 agent-dev agent-core 5425 Dec 25 17:08 monitor.sh
learner$ sudo -u agent-admin test -x $AGENT_HOME/bin/monitor.sh && echo "admin 실행 가능"
admin 실행 가능
learner$ sudo -u agent-admin test -w $AGENT_HOME/bin/monitor.sh || echo "admin 수정 불가"
admin 수정 불가
learner$ sudo -u agent-test sh -c "$AGENT_HOME/bin/monitor.sh"
sh: 1: /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
```

고치는 사람(`agent-dev`)과 실행하는 사람(`agent-admin`)이 나뉘어 있고, 핵심 그룹 밖의 `agent-test`는 실행할 수 없습니다.

## 3. 네 가지 상태의 점검 결과

### 3-1. 정상

```text
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] 메모리 사용률 12.2% (기준 10%)
종료 코드 0
learner$ sudo tail -n 1 /var/log/agent-app/monitor.log
[2026-12-25 17:08:31] PID:302 CPU:16.7% MEM:12.2% DISK_USED:24%
learner$ sudo tail -n 1 /var/log/agent-app/monitor-warn.log
[2026-12-25 17:08:31] [WARNING] 메모리 사용률 12.2% (기준 10%)
```

앱과 포트, 방화벽이 모두 정상이라 0으로 끝났습니다. 메모리 경고는 장애가 아닙니다. 이 서버는 아무 일도 하지 않을 때의 사용률이 이미 기준 10%를 넘습니다. 기준에 대한 판단은 6번에 적었습니다.

### 3-2. 애플리케이션이 멈춤

```text
learner$ sudo pkill -u agent-admin -f "^$AGENT_HOME/agent-app-linux-"; sleep 1
learner$ sudo wc -l /var/log/agent-app/monitor.log
1 /var/log/agent-app/monitor.log
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[ERROR] process: 애플리케이션 프로세스가 없습니다 (^/home/agent-admin/agent-app/agent-app-linux-)
종료 코드 1
learner$ sudo tail -n 1 /var/log/agent-app/monitor-warn.log
[2026-12-25 17:08:32] [ERROR] process: 애플리케이션 프로세스가 없습니다 (^/home/agent-admin/agent-app/agent-app-linux-)
learner$ sudo wc -l /var/log/agent-app/monitor.log
1 /var/log/agent-app/monitor.log
```

1로 끝나고, 이유는 경고 파일에 남았으며, `monitor.log`의 줄 수는 늘지 않았습니다.

**프로세스는 있는데 포트가 닫힌 경우**도 확인했습니다. `sleep`을 같은 이름 꼴로 복사해, 떠 있지만 포트를 열지 않는 프로세스를 흉내 냈습니다.

```text
learner$ sudo install -o agent-admin -g agent-core -m 750 /usr/bin/sleep $AGENT_HOME/agent-app-linux-fake
learner$ (sudo -u agent-admin $AGENT_HOME/agent-app-linux-fake 5 > /dev/null 2>&1 &); sleep 1
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[ERROR] port: 15034 포트가 리슨 상태가 아닙니다 (PID:399)
종료 코드 1
learner$ sleep 5; sudo rm $AGENT_HOME/agent-app-linux-fake
```

프로세스만 보면 정상으로 보이는 상태를 포트 점검이 잡아냈습니다. 둘을 모두 보는 이유입니다.

되돌리기: 애플리케이션을 다시 실행했습니다.

```text
learner$ sudo bash /opt/provided/setup.sh | tail -n 2 | head -n 1
  포트 15034 리슨 중. 실행 로그: /tmp/agent-app.log
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] CPU 사용률 20.5% (기준 20%)
[WARNING] 메모리 사용률 12.8% (기준 10%)
종료 코드 0
```

### 3-3. 방화벽이 꺼짐

```text
learner$ sudo ufw disable
Firewall stopped and disabled on system startup
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] firewall: 방화벽이 꺼져 있거나 상태를 확인할 수 없습니다
[WARNING] 메모리 사용률 13.5% (기준 10%)
종료 코드 0
learner$ sudo tail -n 1 /var/log/agent-app/monitor.log
[2026-12-25 17:08:45] PID:553 CPU:15.2% MEM:13.5% DISK_USED:24%
learner$ sudo grep firewall /var/log/agent-app/monitor-warn.log
[2026-12-25 17:08:44] [WARNING] firewall: 방화벽이 꺼져 있거나 상태를 확인할 수 없습니다
learner$ sudo ufw --force enable
Firewall is active and enabled on system startup
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] CPU 사용률 20.8% (기준 20%)
[WARNING] 메모리 사용률 13.6% (기준 10%)
종료 코드 0
```

경고를 남기고도 끝까지 진행해 0으로 끝났고 기록도 한 줄 늘었습니다. 다시 켜자 경고가 사라졌습니다.

### 3-4. CPU 부하

```text
learner$ nproc
2
learner$ for i in $(seq $(nproc)); do (timeout 8 yes > /dev/null &); done; sleep 1
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] CPU 사용률 100.0% (기준 20%)
[WARNING] 메모리 사용률 14.0% (기준 10%)
종료 코드 0
learner$ sudo tail -n 1 /var/log/agent-app/monitor.log
[2026-12-25 17:08:49] PID:553 CPU:100.0% MEM:14.0% DISK_USED:24%
learner$ sleep 9
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] 메모리 사용률 13.6% (기준 10%)
종료 코드 0
learner$ sudo tail -n 1 /var/log/agent-app/monitor.log
[2026-12-25 17:09:00] PID:553 CPU:12.8% MEM:13.6% DISK_USED:24%
```

부하를 주는 동안만 CPU 경고가 나오고, 끝나면 사라집니다. 앱이 살아 있으므로 종료 코드는 둘 다 0입니다.

### 네 상태의 실행 화면

위 3-1~3-4의 출력 원문을 터미널 모양 그림으로 옮긴 것입니다. 글자는 원문 그대로입니다.

| 상태 | 실행 화면 | 확인할 곳 |
|---|---|---|
| 정상 | ![정상](screens/1-normal.svg) | 종료 코드 0, `monitor.log`에 한 줄 |
| 앱이 멈춤 | ![앱이 멈춤](screens/2-app-stopped.svg) | `[ERROR] process`, 종료 코드 1, 줄 수 그대로 |
| 방화벽이 꺼짐 | ![방화벽이 꺼짐](screens/3-firewall-off.svg) | `[WARNING] firewall`, 종료 코드 0 |
| CPU 부하 | ![CPU 부하](screens/4-cpu-load.svg) | `CPU 사용률 100.0%`, 종료 코드 0 |

### 정리

| 상태 | 콘솔 | 종료 코드 | monitor.log | monitor-warn.log |
|---|---|---|---|---|
| 정상 | 메모리 경고만 | 0 | 한 줄 | 메모리 경고 |
| 앱이 멈춤 | `[ERROR] process: …` | 1 | 없음 | 한 줄 |
| 포트가 닫힘 | `[ERROR] port: …` | 1 | 없음 | 한 줄 |
| 방화벽이 꺼짐 | `[WARNING] firewall: …` | 0 | 한 줄 | 한 줄 |
| CPU 부하 | `[WARNING] CPU 사용률 …` | 0 | 한 줄 | 한 줄 |

## 4. 로그가 끝없이 커지지 않게 하기 (요구사항 5)

한도를 100바이트로 줄여 12번 실행했습니다. 줄이지 않은 기본값은 10MB입니다.

```text
learner$ for i in $(seq 12); do sudo -u agent-admin LOG_MAX_BYTES=100 $AGENT_HOME/bin/monitor.sh > /dev/null; done
learner$ sudo sh -c 'ls -1 /var/log/agent-app/monitor.log*'
/var/log/agent-app/monitor.log
/var/log/agent-app/monitor.log.1
/var/log/agent-app/monitor.log.2
/var/log/agent-app/monitor.log.3
/var/log/agent-app/monitor.log.4
/var/log/agent-app/monitor.log.5
/var/log/agent-app/monitor.log.6
learner$ for i in $(seq 12); do sudo -u agent-admin LOG_MAX_BYTES=100 $AGENT_HOME/bin/monitor.sh > /dev/null; done
learner$ sudo sh -c 'ls /var/log/agent-app/monitor.log* | wc -l'
10
```

한 줄이 60바이트 남짓이라 두 줄마다 파일이 하나씩 밀려나고, 24번 실행한 뒤에는 지금 파일까지 합쳐 10개에서 멈춥니다. 가장 오래된 기록부터 사라집니다. 기본값인 10MB에서도 넘어가는지, 파일을 10MB로 채워 확인했습니다.

```text
learner$ sudo sh -c 'rm /var/log/agent-app/monitor.log* /var/log/agent-app/monitor-warn.log*'
learner$ sudo -u agent-admin sh -c 'head -c 10485760 /dev/zero | tr "\0" "x" > /var/log/agent-app/monitor.log'
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor.sh > /dev/null
learner$ sudo sh -c 'ls -l /var/log/agent-app/monitor.log*'
-rw-rw---- 1 agent-admin agent-core       64 Dec 25 17:09 /var/log/agent-app/monitor.log
-rw-rw-r-- 1 agent-admin agent-core 10485760 Dec 25 17:09 /var/log/agent-app/monitor.log.1
learner$ sudo rm /var/log/agent-app/monitor.log.1
```

## 5. 1분마다 저절로 실행하기 (요구사항 6)

`agent-admin`의 crontab에 등록했습니다.

```text
learner$ echo "* * * * * $AGENT_HOME/bin/monitor.sh > /dev/null 2>> /var/log/agent-app/cron-error.log" | sudo crontab -u agent-admin -
learner$ sudo -u agent-admin crontab -l
* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2>> /var/log/agent-app/cron-error.log
learner$ sudo wc -l /var/log/agent-app/monitor.log
1 /var/log/agent-app/monitor.log
learner$ sleep 100
learner$ sleep 100
learner$ sudo wc -l /var/log/agent-app/monitor.log
4 /var/log/agent-app/monitor.log
learner$ sudo tail -n 4 /var/log/agent-app/monitor.log
[2026-12-25 17:09:28] PID:553 CPU:16.1% MEM:13.8% DISK_USED:24%
[2026-12-25 17:10:02] PID:553 CPU:14.5% MEM:13.2% DISK_USED:24%
[2026-12-25 17:11:02] PID:553 CPU:11.3% MEM:13.5% DISK_USED:24%
[2026-12-25 17:12:03] PID:553 CPU:3.5% MEM:12.5% DISK_USED:24%
learner$ sudo grep "CRON.*monitor.sh" /var/log/syslog | tail -n 3
2026-12-25T17:10:01.653645+09:00 agent-server CRON[2342]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2>> /var/log/agent-app/cron-error.log)
2026-12-25T17:11:01.778361+09:00 agent-server CRON[2375]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2>> /var/log/agent-app/cron-error.log)
2026-12-25T17:12:01.894331+09:00 agent-server CRON[2409]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2>> /var/log/agent-app/cron-error.log)
learner$ sudo sh -c 'ls -l /var/log/agent-app/cron-error.log; cat /var/log/agent-app/cron-error.log'
-rw-rw-r-- 1 agent-admin agent-core 0 Dec 25 17:10 /var/log/agent-app/cron-error.log
```

손대지 않았는데 매분 한 줄씩 늘었고, 시스템 로그에도 cron이 `agent-admin`으로 실행한 기록이 남았습니다. 오류 파일은 비어 있습니다.

환경 변수가 하나도 없는 상태로 실행해도 되는지 따로 확인했습니다. cron의 `PATH`는 `/usr/bin:/bin`뿐이라, `ufw`가 있는 `/usr/sbin`이 빠져 있습니다.

```text
learner$ sudo -u agent-admin env -i $AGENT_HOME/bin/monitor.sh; echo "종료 코드 $?"
[WARNING] 메모리 사용률 13.9% (기준 10%)
종료 코드 0
```

방화벽 경고가 나오지 않았으므로 `ufw`까지 찾았다는 뜻입니다. 스크립트가 `PATH`와 경로를 스스로 정하고 있기 때문입니다.

## 6. 판단 근거

### 오류와 경고를 나눈 기준

**"서비스가 지금 멈췄는가"** 로 나눴습니다.

- **오류(1):** 프로세스가 없거나 포트가 닫히면 사용자는 이미 쓸 수 없습니다. 이 상태의 CPU 값은 앱에 대해 알려 주는 것이 없으므로 기록하지 않고 바로 끝냅니다.
- **경고(0):** 방화벽이 꺼지거나 사용률이 높아도 서비스는 돌고 있습니다. 여기서 멈추면 정작 문제가 생겼을 때의 사용률 기록이 비게 됩니다.

종료 코드가 이렇게 나뉘어 있으면 다른 프로그램이 `monitor.sh || 알림보내기`처럼 멈춘 경우에만 반응할 수 있습니다.

### 임계값 세 개

| 항목 | 기준 | 어떤 값인가 | 넘었을 때 의심할 것 |
|---|---|---|---|
| CPU | 20% | 위 기록에서 평소 값이 3~17%입니다. 평소보다 조금만 늘어도 걸리는 민감한 기준입니다 | 무한 반복, 요청 급증 |
| 메모리 | 10% | 이 서버에서는 평소 값보다 낮아 매번 경고가 납니다 | 메모리 누수 |
| 디스크 | 80% | 가득 차면 로그도 못 남기고 서비스가 멈춥니다. 치울 시간을 벌려고 20%를 남깁니다 | 로그·업로드 누적 |

메모리 10%는 과제가 정한 값이라 그대로 두었습니다. 하지만 **늘 울리는 경고는 아무도 보지 않게 됩니다.** 실제로 운영한다면 1주일쯤 기록한 뒤 "평소 최댓값보다 조금 위"로 올리고, 한 번이 아니라 3분 연속 넘을 때만 알리겠습니다.

### 명령어를 고른 이유

| 점검 | 고른 것 | 다른 후보와 비교 |
|---|---|---|
| 프로세스 | `pgrep -o -u … -f …` | `ps \| grep`은 grep 자신도 결과에 나옴 |
| 포트 | `ss -tlnH "sport = :15034"` | `netstat`은 기본 설치가 아님. `nc`로 접속해 보면 앱에 빈 접속이 매분 생김 |
| 방화벽 | `sudo -n ufw status` | `/etc/ufw/ufw.conf`는 sudo 없이 읽히지만 **설정값**일 뿐, 실제로 켜졌는지는 모름. 대신 매분 sudo 기록이 인증 로그에 남는 부담이 있음 |
| CPU | `/proc/stat`을 1초 간격으로 두 번 | `top`은 첫 화면이 부팅 뒤 평균이고 버전마다 출력 모양이 다름 |
| 메모리 | `/proc/meminfo`의 `MemAvailable` | `free`의 used만 보면 언제든 비울 수 있는 캐시를 잘못 해석하기 쉬움 |
| 디스크 | `df -P /` | `-P`가 없으면 장치 이름이 길 때 줄이 나뉘어 칸이 밀림 |

`sudo -n`의 `-n`은 암호를 묻지 않고 바로 실패하라는 뜻입니다. cron에는 암호를 넣어 줄 사람이 없어, 이것이 없으면 스크립트가 멈춘 채 기다릴 수 있습니다.

### 로그 순환을 스크립트 안에 넣은 이유

| | 스크립트 안에서 (선택) | logrotate |
|---|---|---|
| 크기를 확인하는 때 | 점검할 때마다(1분) | logrotate가 실행될 때만. 기본은 하루 한 번 |
| 필요한 권한 | `agent-admin`이면 충분 | 시스템 설정을 고칠 관리자 권한 |
| 단점 | 직접 만든 코드라 시험이 필요 | 하루 사이에 10MB를 크게 넘길 수 있음 |

로그 파일이 여럿이거나 여러 프로그램의 것이라면 logrotate로 모으는 편이 관리하기 쉽습니다. 여기서는 파일이 둘뿐이라 스크립트가 맡았습니다. 한 줄이 70바이트 정도라 10MB가 차는 데 약 100일이 걸리고, 로그 종류마다 100MB를 크게 넘지 않습니다.

### 겹쳐 실행될 때

손으로 실행한 순간에 cron도 시작하면 두 프로세스가 동시에 파일 이름을 밀 수 있습니다. `flock`으로 한 번에 하나만 돌게 했고, 20초를 기다려도 차례가 오지 않으면 오류로 알립니다.

## 7. 만들면서 고친 것

처음 실행했을 때 `CPU:%`처럼 값이 비고 이런 오류가 나왔습니다.

```text
awk: cannot open "0" for output (Permission denied)
```

awk의 `printf` 안에서 `span > 0`의 `>`가 비교가 아니라 "파일 0에 쓰기"로 읽힌 것이었습니다. 괄호로 감싸 고쳤습니다. 더 큰 문제는 **값이 비었는데도 종료 코드가 0이었다**는 점입니다. 그래서 세 값이 모두 숫자인지 확인하고, 아니면 오류로 끝내도록 했습니다. 점검 도구가 조용히 틀리는 것이 점검하지 않는 것보다 위험합니다.

## 8. AI의 도움을 받은 부분

스크립트 작성, 실행, 이 문서의 초안을 AI(Claude)와 함께 했고, 출력은 모두 실제로 실행해 얻은 원문입니다.
