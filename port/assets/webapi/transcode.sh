#!/bin/sh
# Supertube 桌面 — 转码 API
#   op=list              inbox 文件列表 (JSON, 只读免鉴权, 同 status.sh 口径)
#   op=jobs              作业列表 (JSON, 只读免鉴权)
#   op=submit&file=X     提交转码 (写, 需 X-Desk 头; X 为 inbox 内纯文件名)
#   op=cancel&id=X      取消 queued 作业 (写)
#   op=clear&id=X       清除 done/failed/cancelled 作业 (写)
# 队列目录 /var/lib/transcode/{inbox,jobs,out}; worker 见 transcode-worker。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
TC=/var/lib/transcode; INBOX=$TC/inbox; JOBS=$TC/jobs; OUT=$TC/out

OP=""; FILE=""; ID=""
old_IFS=$IFS; IFS='&'
for kv in ${QUERY_STRING:-}; do
  case "$kv" in
    op=*)   OP=${kv#op=} ;;
    file=*) FILE=${kv#file=} ;;
    id=*)   ID=${kv#id=} ;;
  esac
done
IFS=$old_IFS
urldec() { printf '%b' "$(printf '%s' "$1" | sed 's/+/ /g; s/%/\\x/g')"; }
FILE=$(urldec "$FILE"); ID=$(urldec "$ID")

jesc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n\t\r' '   '; }
write_guard() {
  [ "${HTTP_X_DESK:-}" = "1" ] && return 0
  printf 'Content-Type: text/plain\r\nStatus: 403 Forbidden\r\n\r\n403 forbidden (missing X-Desk)\n'
  exit 0
}
valid_id() { printf '%s' "$1" | grep -Eq '^[0-9]{14}-[0-9]+$'; }

case "$OP" in
list)
  printf 'Content-Type: application/json\r\n\r\n'
  printf '{"files":['
  sep=""
  if [ -d "$INBOX" ]; then
    for f in "$INBOX"/*; do
      [ -f "$f" ] || continue
      n=${f##*/}
      sz=$(wc -c < "$f" 2>/dev/null | tr -d ' ')
      case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
      printf '%s{"name":"%s","size":%s}' "$sep" "$(jesc "$n")" "$sz"
      sep=","
    done
  fi
  printf ']}\n'
  ;;
jobs)
  printf 'Content-Type: application/json\r\n\r\n'
  printf '{"jobs":['
  sep=""
  if [ -d "$JOBS" ]; then
    for d in "$JOBS"/*/; do
      [ -d "$d" ] || continue
      jd=${d%/}; id=${jd##*/}
      src=$(jesc "$(cat "$jd/src" 2>/dev/null)")
      st=$(cat "$jd/state" 2>/dev/null); [ -n "$st" ] || st=unknown
      cr=$(cat "$jd/created" 2>/dev/null); case "$cr" in ''|*[!0-9]*) cr=0 ;; esac
      up=$(cat "$jd/updated" 2>/dev/null);  case "$up" in ''|*[!0-9]*) up=0 ;; esac
      ob=$(cat "$jd/out" 2>/dev/null); ob=${ob##*/}; ob=$(jesc "$ob")
      printf '%s{"id":"%s","src":"%s","state":"%s","created":%s,"updated":%s,"out":"%s"}' \
        "$sep" "$id" "$src" "$st" "$cr" "$up" "$ob"
      sep=","
    done
  fi
  printf ']}\n'
  ;;
submit)
  write_guard
  printf 'Content-Type: text/plain\r\n\r\n'
  case "$FILE" in
    ''|*/*|*..*|.*) printf 'fail: bad file name\n'; exit 0 ;;
  esac
  lower=$(printf '%s' "$FILE" | tr 'A-Z' 'a-z')
  case "$lower" in
    *.mp4|*.mov|*.m4v|*.avc|*.mkv) ;;
    *) printf 'fail: unsupported extension (mp4/mov/m4v/avc/mkv)\n'; exit 0 ;;
  esac
  [ -f "$INBOX/$FILE" ] || { printf 'fail: not in inbox: %s\n' "$FILE"; exit 0; }
  [ -s "$INBOX/$FILE" ] || { printf 'fail: empty file\n'; exit 0; }
  mkdir -p "$JOBS" 2>/dev/null || true
  id="$(date +%Y%m%d%H%M%S)-$$"
  jd="$JOBS/$id"
  if ! mkdir "$jd" 2>/dev/null; then printf 'fail: cannot create job dir\n'; exit 0; fi
  chmod 0777 "$jd" 2>/dev/null || true
  now=$(date +%s)
  printf '%s\n' "$FILE" > "$jd/src"
  printf 'queued\n' > "$jd/state"
  printf '%s\n' "$now" > "$jd/created"
  printf '%s\n' "$now" > "$jd/updated"
  printf 'queued %s\n' "$id"
  ;;
cancel)
  write_guard
  printf 'Content-Type: text/plain\r\n\r\n'
  valid_id "$ID" || { printf 'fail: bad id\n'; exit 0; }
  jd="$JOBS/$ID"
  [ -d "$jd" ] || { printf 'fail: no such job\n'; exit 0; }
  st=$(cat "$jd/state" 2>/dev/null)
  if [ "$st" = queued ]; then
    printf 'cancelled\n' > "$jd/state" 2>/dev/null || { printf 'fail: cannot write state\n'; exit 0; }
    printf '%s\n' "$(date +%s)" > "$jd/updated" 2>/dev/null || true
    printf 'cancelled %s\n' "$ID"
  else
    printf 'fail: not queued (state=%s)\n' "$st"
  fi
  ;;
clear)
  write_guard
  printf 'Content-Type: text/plain\r\n\r\n'
  valid_id "$ID" || { printf 'fail: bad id\n'; exit 0; }
  jd="$JOBS/$ID"
  [ -d "$jd" ] || { printf 'fail: no such job\n'; exit 0; }
  st=$(cat "$jd/state" 2>/dev/null)
  case "$st" in
    done|failed|cancelled) rm -rf "$jd" && printf 'cleared %s\n' "$ID" || printf 'fail: rm failed\n' ;;
    *) printf 'fail: cannot clear state=%s (only done/failed/cancelled)\n' "$st" ;;
  esac
  ;;
*)
  printf 'Content-Type: text/plain\r\n\r\n'
  printf 'usage: op=list|jobs (read) / submit&file=X|cancel&id=X|clear&id=X (write, X-Desk)\n'
  ;;
esac
exit 0
