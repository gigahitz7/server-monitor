#!/bin/bash
# 밀려난 로그(monitor.log.N, monitor-warn.log.N)를 정리한다. 지금 쓰는 파일은 건드리지 않는다.
#   마지막으로 쓴 지 7일이 지나면  → archive/ 로 압축해 옮긴다
#   30일이 지난 압축 파일은       → 지운다
# 사용법: log-retention.sh [--dry-run]
export PATH=/usr/bin:/bin LC_ALL=C
umask 007
LOG_DIR="${LOG_DIR:-/var/log/agent-app}"
ARCHIVE="$LOG_DIR/archive"                 # LOG_DIR은 절대 경로로 준다
COMPRESS_DAYS=7
DELETE_DAYS=30
DRY=""; [ "$1" = "--dry-run" ] && DRY=1

[ -d "$LOG_DIR" ] || { echo "[ERROR] 로그 디렉토리가 없습니다: $LOG_DIR" >&2; exit 1; }
[ -w "$LOG_DIR" ] || { echo "[ERROR] 로그 디렉토리에 쓸 권한이 없습니다: $LOG_DIR" >&2; exit 1; }
cd "$LOG_DIR" || exit 1                   # find는 시작한 디렉토리로 돌아갈 수 있어야 한다. sudo로 부르면 그곳이 남의 홈일 수 있다
[ -n "$DRY" ] || mkdir -p "$ARCHIVE" || exit 1

packed=0 removed=0 failed=0
# 분 단위로 비교한다. -mtime은 하루 미만을 버려서 하루 가까이 늦게 걸린다
while IFS= read -r -d '' f; do
    to="$ARCHIVE/$(basename "$f")-$(date -r "$f" +%Y%m%d-%H%M%S).gz"
    echo "압축: $f → $to"
    if [ -n "$DRY" ]; then packed=$((packed + 1)); continue; fi
    # 압축이 온전한지 확인한 뒤에만 원본을 지운다. 날짜는 원본 것을 물려준다
    if gzip -c "$f" > "$to.part" && gzip -t < "$to.part" && touch -r "$f" "$to.part" \
        && mv "$to.part" "$to" && rm "$f"; then
        packed=$((packed + 1))
    else
        rm -f "$to.part"; failed=$((failed + 1)); echo "[ERROR] 압축하지 못했습니다: $f" >&2
    fi
done < <(find "$LOG_DIR" -maxdepth 1 -type f \( -name 'monitor.log.[0-9]' -o -name 'monitor-warn.log.[0-9]' \) \
    -mmin +$((COMPRESS_DAYS * 1440)) -print0)

if [ -d "$ARCHIVE" ]; then
    while IFS= read -r -d '' f; do
        echo "삭제: $f"
        if [ -n "$DRY" ] || rm "$f"; then removed=$((removed + 1)); else failed=$((failed + 1)); fi
    done < <(find "$ARCHIVE" -maxdepth 1 -type f -name 'monitor*.gz' -mmin +$((DELETE_DAYS * 1440)) -print0)
fi

echo "압축 ${packed}개, 삭제 ${removed}개, 실패 ${failed}개${DRY:+ (미리 보기. 바꾼 것은 없습니다)}"
[ "$failed" -eq 0 ]
