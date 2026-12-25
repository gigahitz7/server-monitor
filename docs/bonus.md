# 보너스: 요약 보고서와 로그 보관

## 1. 요약 보고서

[`bin/monitor-report.sh`](../bin/monitor-report.sh)는 `monitor.log`를 읽어 평균, 최대, 최소, 기록 수를 보여 줍니다. 최댓값이 나온 시각도 함께 보여 주어 그때의 다른 로그를 찾아볼 수 있습니다.

```text
learner$ . /etc/profile.d/agent-env.sh
learner$ sudo cat /var/log/agent-app/monitor.log
[2026-12-25 17:09:28] PID:553 CPU:16.1% MEM:13.8% DISK_USED:24%
[2026-12-25 17:10:02] PID:553 CPU:14.5% MEM:13.2% DISK_USED:24%
[2026-12-25 17:11:02] PID:553 CPU:11.3% MEM:13.5% DISK_USED:24%
[2026-12-25 17:12:03] PID:553 CPU:3.5% MEM:12.5% DISK_USED:24%
[2026-12-25 17:12:50] PID:553 CPU:19.8% MEM:13.9% DISK_USED:24%
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor-report.sh
기간   : 2026-12-25 17:09:28 ~ 2026-12-25 17:12:50
기록 수: 5

            AVG      MAX      MIN   MAX AT
CPU       13.0%    19.8%     3.5%   2026-12-25 17:12:50
MEM       13.4%    13.9%    12.5%   2026-12-25 17:12:50
DISK      24.0%    24.0%    24.0%   2026-12-25 17:09:28
```

시각 범위를 줄 수 있습니다. 끝 시각은 적은 자리까지만 비교하므로 `17:05`라고 적으면 17시 5분 59초까지 들어갑니다.

```text
learner$ T=$(sudo sed -n '2s/^.\(.\{16\}\).*/\1/p' /var/log/agent-app/monitor.log); echo "$T"
2026-12-25 17:10
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor-report.sh "$T" "$T"
기간   : 2026-12-25 17:10:02 ~ 2026-12-25 17:10:02
기록 수: 1

            AVG      MAX      MIN   MAX AT
CPU       14.5%    14.5%    14.5%   2026-12-25 17:10:02
MEM       13.2%    13.2%    13.2%   2026-12-25 17:10:02
DISK      24.0%    24.0%    24.0%   2026-12-25 17:10:02
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor-report.sh "2020-01-01" "2020-01-02"; echo "종료 코드 $?"
조건에 맞는 기록이 없습니다
종료 코드 1
learner$ sudo -u agent-admin $AGENT_HOME/bin/monitor-report.sh "어제"; echo "종료 코드 $?"
시각은 'YYYY-MM-DD HH:MM' 꼴로 적습니다: 어제
종료 코드 2
```

첫 보고서의 결과를 다른 방법으로 계산해 맞춰 봤습니다.

```text
learner$ sudo cat /var/log/agent-app/monitor.log | grep -o 'CPU:[0-9.]*' | cut -d: -f2 | sort -n | awk '{ s += $1; v[NR] = $1 } END { printf "CPU 평균 %.1f 최대 %.1f 최소 %.1f 개수 %d\n", s / NR, v[NR], v[1], NR }'
CPU 평균 13.0 최대 19.8 최소 3.5 개수 5
```

이 사이에 cron이 한 줄을 더 남겼다면 개수가 하나 많을 수 있습니다.

## 2. 로그 보관

[`bin/log-retention.sh`](../bin/log-retention.sh)의 규칙입니다.

| 대상 | 조건 | 처리 |
|---|---|---|
| `monitor.log`, `monitor-warn.log` | 지금 쓰는 파일 | 건드리지 않음 |
| `monitor.log.1`~`.9`, 경고 로그도 같음 | 마지막으로 쓴 지 7일 초과 | `archive/`로 압축해 옮김 |
| `archive/monitor*.gz` | 마지막으로 쓴 지 30일 초과 | 삭제 |

7일이 지난 파일을 실제로 기다릴 수 없어, 날짜를 과거로 바꾼 시험 파일을 만들었습니다.

```text
learner$ L=/var/log/agent-app
learner$ sudo -u agent-admin sh -c "echo '3일 전 기록' > $L/monitor.log.1; touch -d '3 days ago' $L/monitor.log.1"
learner$ sudo -u agent-admin sh -c "echo '8일 전 기록' > $L/monitor.log.2; touch -d '8 days ago' $L/monitor.log.2"
learner$ sudo -u agent-admin sh -c "echo '40일 전 기록' > $L/monitor.log.3; touch -d '40 days ago' $L/monitor.log.3"
learner$ sudo -u agent-admin $AGENT_HOME/bin/log-retention.sh --dry-run
압축: /var/log/agent-app/monitor.log.3 → /var/log/agent-app/archive/monitor.log.3-20261115-171251.gz
압축: /var/log/agent-app/monitor.log.2 → /var/log/agent-app/archive/monitor.log.2-20261217-171251.gz
압축 2개, 삭제 0개, 실패 0개 (미리 보기. 바꾼 것은 없습니다)
learner$ sudo -u agent-admin $AGENT_HOME/bin/log-retention.sh; echo "종료 코드 $?"
압축: /var/log/agent-app/monitor.log.3 → /var/log/agent-app/archive/monitor.log.3-20261115-171251.gz
압축: /var/log/agent-app/monitor.log.2 → /var/log/agent-app/archive/monitor.log.2-20261217-171251.gz
삭제: /var/log/agent-app/archive/monitor.log.3-20261115-171251.gz
압축 2개, 삭제 1개, 실패 0개
종료 코드 0
learner$ sudo sh -c "ls $L/monitor.log*; ls -l $L/archive"
/var/log/agent-app/monitor.log	/var/log/agent-app/monitor.log.1
total 4
-rw-rw---- 1 agent-admin agent-core 51 Dec 17 17:12 monitor.log.2-20261217-171251.gz
learner$ sudo sh -c "zcat $L/archive/monitor.log.2-*.gz"
8일 전 기록
```

3일 된 파일은 남고, 8일 된 파일은 압축되고, 40일 된 파일은 압축된 뒤 같은 실행에서 지워졌습니다. 압축 파일이 원본의 날짜를 물려받기 때문에 30일은 "압축한 날"이 아니라 "마지막으로 기록한 날"부터 셉니다.

**예외 상황**

```text
learner$ sudo -u agent-admin $AGENT_HOME/bin/log-retention.sh; echo "종료 코드 $?"
압축 0개, 삭제 0개, 실패 0개
종료 코드 0
learner$ sudo -u agent-admin LOG_DIR=/없는/경로 $AGENT_HOME/bin/log-retention.sh; echo "종료 코드 $?"
[ERROR] 로그 디렉토리가 없습니다: /없는/경로
종료 코드 1
learner$ sudo -u agent-admin LOG_DIR=/etc $AGENT_HOME/bin/log-retention.sh; echo "종료 코드 $?"
[ERROR] 로그 디렉토리에 쓸 권한이 없습니다: /etc
종료 코드 1
```

| 상황 | 처리 |
|---|---|
| 대상이 0개 | 0개라고 알리고 정상 종료(0). 할 일이 없는 것은 오류가 아님 |
| 디렉토리가 없음, 권한 없음 | 이유를 알리고 1로 종료 |
| 압축 도중 실패(디스크 부족 등) | 임시 파일(`.part`)만 지우고 원본은 남김. 압축이 온전한지 확인한 뒤에만 원본을 지움 |

매일 새벽에 저절로 실행되도록 등록했습니다.

```text
learner$ (sudo crontab -u agent-admin -l; echo "10 3 * * * $AGENT_HOME/bin/log-retention.sh > /dev/null 2>> /var/log/agent-app/cron-error.log") | sudo crontab -u agent-admin -
learner$ sudo crontab -u agent-admin -l
* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2>> /var/log/agent-app/cron-error.log
10 3 * * * /home/agent-admin/agent-app/bin/log-retention.sh > /dev/null 2>> /var/log/agent-app/cron-error.log
```

**왜 7일과 30일인가.** 최근 일주일은 장애를 살필 때 바로 열어 봐야 하므로 압축하지 않습니다. 한 달이 지난 분 단위 기록은 다시 볼 일이 드뭅니다. 월별 추세가 필요하면 지우기 전에 1번 보고서의 결과를 따로 남기는 편이 낫습니다.
