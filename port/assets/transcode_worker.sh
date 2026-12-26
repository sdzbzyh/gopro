#!/bin/sh
# Supertube 转码后台 worker — 消费 /var/lib/transcode/jobs 队列 (硬件单发, 串行)
# 管线: ffmpeg demux (视频copy→ES, 音频copy→ADTS) → xct(.32, GOPR_wnc.ins)
#       → faststart remux → /var/lib/transcode/out/<源名>.transcoded.mp4
# 状态: 每 job 目录内 state/src/created/updated/out/log 文件, 供 Web API (transcode.sh) 读
# 已证配方 (E6b-E6d): xct 必须前台且 stdin 喂入防 REPL EOF/SIGTTIN; worker 用 FIFO(RDWR)
# 喂入 — tail 管道法在 xct 退出后 tail 不退会挂死 worker (E7a 实证), 故不用。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
TC=/var/lib/transcode
INBOX=$TC/inbox; JOBS=$TC/jobs; OUT=$TC/out; WORK=$TC/work
LEDSTATE=$TC/led.state
mkdir -p "$INBOX" "$JOBS" "$OUT" "$WORK" /morega
chmod 0777 "$TC" "$INBOX" "$JOBS" "$OUT" 2>/dev/null || true

log() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" >> /var/log/transcode.log 2>/dev/null || true; }
led() { printf '%s %s\n' "$1" "$(date +%s)" > "$LEDSTATE.tmp" 2>/dev/null && mv "$LEDSTATE.tmp" "$LEDSTATE"; }
setstate() { # $1=jobdir $2=state
  printf '%s\n' "$2" > "$1/state" 2>/dev/null || true
  printf '%s\n' "$(date +%s)" > "$1/updated" 2>/dev/null || true
}

wait_driver() {
  n=0
  while [ ! -e /dev/vixs/xcodedrv ] && [ $n -lt 60 ]; do sleep 2; n=$((n+1)); done
  [ -e /dev/vixs/xcodedrv ]
}

process() { # $1=jobdir
  d=$1
  src=$(cat "$d/src" 2>/dev/null)
  if [ -z "$src" ] || [ ! -f "$INBOX/$src" ]; then
    echo "source missing: $src" >> "$d/log" 2>/dev/null || true
    setstate "$d" failed; led error; return
  fi
  setstate "$d" running; led busy
  echo "=== start $src $(date) ===" >> "$d/log"
  rm -rf "$WORK"; mkdir -p "$WORK" /morega
  # 1) demux 视频 → 裸 ES (copy 无损; .avc 输入同样适用)
  if ! ffmpeg -y -v error -i "$INBOX/$src" -map 0:v:0 -c copy -f h264 "$WORK/video.avc" >>"$d/log" 2>&1; then
    echo "demux video failed" >> "$d/log"
    setstate "$d" failed; led error; return
  fi
  # 2) demux 音频 (可选: 无音轨则纯视频继续)
  have_audio=0
  if ffmpeg -y -v error -i "$INBOX/$src" -map 0:a:0 -c copy "$WORK/audio.aac" >>"$d/log" 2>&1 && [ -s "$WORK/audio.aac" ]; then
    have_audio=1
  else
    echo "no audio track (video-only job)" >> "$d/log"
  fi
  # 3) 硬件转码 (timeout 900s 兜底防挂死; 正常 .32 数秒自终)
  cp "$WORK/video.avc" /morega/GOPR0088_out.avc
  rm -f /morega/GOPR0088_result.avc
  rm -f "$WORK/infifo"; mkfifo "$WORK/infifo"
  exec 3<>"$WORK/infifo"
  timeout 900 /usr/local/bin/xct -f /usr/local/share/xct/cfg/1920x1080p24/GOPR_wnc.ins <&3 >>"$d/log" 2>&1
  exec 3<&-
  rm -f "$WORK/infifo"
  if [ ! -s /morega/GOPR0088_result.avc ]; then
    echo "xct produced no result (see log above)" >> "$d/log"
    setstate "$d" failed; led error; return
  fi
  # 4) remux 回填音频 (faststart = moov 前置, 对齐原厂 CMp4ReorderMoovInFront)
  base=$(printf '%s' "$src" | sed 's/\.[^.]*$//')
  out="$OUT/$base.transcoded.mp4"
  if [ "$have_audio" = 1 ]; then
    ffmpeg -y -v error -i /morega/GOPR0088_result.avc -i "$WORK/audio.aac" \
      -map 0:v -map 1:a -c copy -movflags +faststart "$out" >>"$d/log" 2>&1
  else
    ffmpeg -y -v error -i /morega/GOPR0088_result.avc \
      -map 0:v -c copy -movflags +faststart "$out" >>"$d/log" 2>&1
  fi
  if [ -s "$out" ]; then
    printf '%s\n' "$out" > "$d/out" 2>/dev/null || true
    setstate "$d" done; led done
    echo "=== done -> $out $(date) ===" >> "$d/log"
  else
    echo "remux failed" >> "$d/log"
    setstate "$d" failed; led error
  fi
}

led idle
log "transcode-worker started pid=$$"
while true; do
  job=""
  for d in "$JOBS"/*/; do
    [ -d "$d" ] || continue
    [ "$(cat "$d/state" 2>/dev/null)" = queued ] && { job=${d%/}; break; }
  done
  if [ -n "$job" ]; then
    if wait_driver; then
      process "$job"
    else
      echo "driver not ready (no /dev/vixs/xcodedrv after 120s)" >> "$job/log" 2>/dev/null || true
      setstate "$job" failed; led error
    fi
  else
    st=$(awk '{print $1}' "$LEDSTATE" 2>/dev/null)
    case "$st" in
      done|error) sleep 5; led idle ;;
    esac
    sleep 2
  fi
done
