#!/bin/sh
# Supertube 桌面 — 系统设置 API (全部为写操作, 需 X-Desk 头)
#   op=hostname&value=      主机名
#   op=tz&zone=             时区 (/usr/share/zoneinfo/<zone>)
#   op=ntp&servers=a,b,c    NTP 服务器列表 → /etc/gopro/ntp.servers
#   op=ntp_run              立即校时 (异步, 结果见 日志→校时)
#   op=led&preset=red|green|off          8 灯全控
#   op=led&id=0..7|all&a=&b=&c=          单灯/全灯三通道 (0..1000)
#   op=passwd&target=root|fb&pass=       改密码 (root ≥8位; filebrowser ≥12位)
#   op=svc&name=smb|dlna|aria2&act=start|stop|restart
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# 鉴权先行: 全部为写操作; CGI 的 Status 头必须在头结束空行之前发 → 真 HTTP 403
[ "${HTTP_X_DESK:-}" = "1" ] || { printf 'Content-Type: text/plain\r\nStatus: 403 Forbidden\r\n\r\n403 forbidden (missing X-Desk)\n'; exit 0; }
printf 'Content-Type: text/plain\r\n\r\n'

OP=""; VALUE=""; PASS=""; NAME=""; ACT=""; ZONE=""; SERVERS=""; ID=""; A=""; B=""; C=""; TARGET=""; PRESET=""
old_IFS=$IFS; IFS='&'
for kv in $QUERY_STRING; do
  case "$kv" in
    op=*)     OP=${kv#op=} ;;
    value=*)  VALUE=${kv#value=} ;;
    pass=*)   PASS=${kv#pass=} ;;
    name=*)   NAME=${kv#name=} ;;
    act=*)    ACT=${kv#act=} ;;
    zone=*)   ZONE=${kv#zone=} ;;
    servers=*) SERVERS=${kv#servers=} ;;
    id=*)     ID=${kv#id=} ;;
    a=*)      A=${kv#a=} ;;
    b=*)      B=${kv#b=} ;;
    c=*)      C=${kv#c=} ;;
    target=*) TARGET=${kv#target=} ;;
    preset=*) PRESET=${kv#preset=} ;;
  esac
done
IFS=$old_IFS
urldec() { printf '%b' "$(printf '%s' "$1" | sed 's/+/ /g; s/%/\\x/g')"; }
VALUE=$(urldec "$VALUE"); PASS=$(urldec "$PASS"); ZONE=$(urldec "$ZONE")
SERVERS=$(urldec "$SERVERS"); NAME=$(urldec "$NAME")

# 按 pid 逐个杀 (不用 killall — 保持可移植, busybox/Debian 通用)
kill_by_name() { for p in $(pidof "$1" 2>/dev/null); do kill "$p" 2>/dev/null || true; done; }
# 等进程退出 (最多 $2 秒, 默认 4), 仍活着 KILL 兜底 — 修 stop 后立即查状态的竞态 (aria2 SIGTERM 优雅退出慢)
wait_gone() {
  n=0
  while pidof "$1" >/dev/null 2>&1 && [ "$n" -lt "${2:-4}" ]; do sleep 1; n=$((n+1)); done
  if pidof "$1" >/dev/null 2>&1; then
    for p in $(pidof "$1"); do kill -9 "$p" 2>/dev/null || true; done
    sleep 1
  fi
  return 0
}

case "$OP" in
hostname)
  printf '%s' "$VALUE" | grep -Eq '^[A-Za-z0-9-]{1,32}$' \
    || { printf 'fail: 仅字母/数字/连字符, ≤32 字符\n'; exit 0; }
  printf '%s\n' "$VALUE" > /etc/hostname
  hostname "$VALUE" 2>/dev/null || true
  if grep -q '^127.0.1.1' /etc/hosts 2>/dev/null; then
    sed -i "s/^127.0.1.1.*/127.0.1.1\t$VALUE/" /etc/hosts
  else
    printf '127.0.1.1\t%s\n' "$VALUE" >> /etc/hosts
  fi
  printf 'hostname → %s (SSH 新连接生效)\n' "$VALUE"
  ;;

tz)
  # 层级时区名 (Asia/Hong_Kong) 必须允许 /; 禁 . 与空段 → 挡 ../../ 穿越
  [ ${#ZONE} -le 80 ] && printf '%s' "$ZONE" | grep -Eq '^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$' \
    || { printf 'fail: 时区格式非法\n'; exit 0; }
  [ -f "/usr/share/zoneinfo/$ZONE" ] || { printf 'fail: zoneinfo 不存在: %s\n' "$ZONE"; exit 0; }
  ln -sf "/usr/share/zoneinfo/$ZONE" /etc/localtime
  printf '%s\n' "$ZONE" > /etc/timezone
  printf 'timezone → %s (已运行进程不受影响, 新进程生效)\n' "$ZONE"
  ;;

ntp)
  mkdir -p /etc/gopro
  tmp=/etc/gopro/ntp.servers.tmp
  : > "$tmp"
  bad=0; cnt=0
  old_IFS2=$IFS; IFS=','
  for s in $SERVERS; do
    s=$(printf '%s' "$s" | sed 's/^ *//; s/ *$//')
    [ -n "$s" ] || continue
    if printf '%s' "$s" | grep -Eq '^[A-Za-z0-9.-]{1,64}$'; then
      printf '%s\n' "$s" >> "$tmp"; cnt=$((cnt+1))
    else
      bad=1
    fi
  done
  IFS=$old_IFS2
  if [ "$bad" -eq 0 ] && [ "$cnt" -gt 0 ]; then
    mv "$tmp" /etc/gopro/ntp.servers
    printf 'NTP 服务器已保存 (%s 个), 开机/手动校时将使用\n' "$cnt"
  else
    rm -f "$tmp"
    printf 'fail: 列表为空或含非法项 (仅字母数字 . -)\n'
  fi
  ;;

ntp_run)
  printf '校时已启动 (进度见 日志→校时)\n'
  (
    set +e
    ARGS=""
    if [ -s /etc/gopro/ntp.servers ]; then
      while read -r s; do [ -n "$s" ] && ARGS="$ARGS -p $s"; done < /etc/gopro/ntp.servers
    fi
    [ -n "$ARGS" ] || ARGS=" -p time.cloudflare.com -p pool.ntp.org -p ntp.aliyun.com -p cn.ntp.org.cn"
    echo "手动校时 $(date)" >> /var/log/ntp.log
    ntpd -q $ARGS >> /var/log/ntp.log 2>&1 \
      || { SRV=$(tr '\n' ' ' < /etc/gopro/ntp.servers 2>/dev/null); [ -n "$SRV" ] || SRV="pool.ntp.org"; ntpdate -u $SRV >> /var/log/ntp.log 2>&1; } \
      || echo "校时失败 (ntpd/ntpdate 均不可用)" >> /var/log/ntp.log
    echo "校时后: $(date)" >> /var/log/ntp.log
  ) >/dev/null 2>&1 &
  ;;

led)
  SYSLED=/sys/class/led_status_set/status_set
  [ -e "$SYSLED" ] || { printf 'fail: LED sysfs 不存在\n'; exit 0; }
  if [ -n "$PRESET" ]; then
    case "$PRESET" in
      red)   V="1000, 0, 0" ;;
      green) V="0, 1000, 0" ;;
      off)   V="0, 0, 0" ;;
      *) printf 'fail: preset=red|green|off\n'; exit 0 ;;
    esac
    for i in 0 1 2 3 4 5 6 7; do
      printf '%s, %s\n' "$i" "$V" > "$SYSLED" 2>/dev/null || true
    done
    printf 'LED preset=%s (id0..7)\n' "$PRESET"
    exit 0
  fi
  for v in "$A" "$B" "$C"; do
    printf '%s' "$v" | grep -Eq '^[0-9]{1,4}$' || { printf 'fail: 数值须为 0..1000 整数\n'; exit 0; }
    [ "$v" -le 1000 ] || { printf 'fail: 数值须为 0..1000\n'; exit 0; }
  done
  if [ "$ID" = "all" ]; then
    for i in 0 1 2 3 4 5 6 7; do
      printf '%s, %s, %s, %s\n' "$i" "$A" "$B" "$C" > "$SYSLED" 2>/dev/null || true
    done
    printf 'LED all ← %s, %s, %s\n' "$A" "$B" "$C"
  else
    printf '%s' "$ID" | grep -Eq '^[0-7]$' || { printf 'fail: id 0..7 或 all\n'; exit 0; }
    printf '%s, %s, %s, %s\n' "$ID" "$A" "$B" "$C" > "$SYSLED" \
      && printf 'LED id=%s ← %s, %s, %s\n' "$ID" "$A" "$B" "$C" \
      || printf 'fail: 写入 sysfs 失败\n'
  fi
  ;;

passwd)
  case "$TARGET" in
    root)
      [ "${#PASS}" -ge 8 ] || { printf 'fail: root 密码至少 8 位\n'; exit 0; }
      if printf 'root:%s\n' "$PASS" | chpasswd 2>/dev/null; then
        printf 'root 密码已修改\n'
      else
        printf 'fail: chpasswd 执行失败\n'
      fi
      ;;
    fb)
      [ "${#PASS}" -ge 12 ] || { printf 'fail: filebrowser 密码至少 12 位\n'; exit 0; }
      command -v filebrowser >/dev/null 2>&1 || { printf 'fail: filebrowser 未安装\n'; exit 0; }
      # bbolt 单写者: 先停服务解锁 DB, 改完再拉起 (与 filebrowser.start 同参数)
      for p in $(pidof filebrowser 2>/dev/null); do kill "$p" 2>/dev/null || true; done
      [ -f /run/filebrowser.pid ] && rm -f /run/filebrowser.pid
      sleep 1
      if filebrowser users update admin --password "$PASS" --database /var/lib/filebrowser.db \
           >>/var/log/filebrowser.log 2>&1; then
        start-stop-daemon -S -q -b -m -p /run/filebrowser.pid -- \
          /usr/local/bin/filebrowser --root / --database /var/lib/filebrowser.db \
          --address 0.0.0.0 --port 8080 \
          >>/var/log/filebrowser.log 2>&1 || true
        printf 'filebrowser admin 密码已修改 (服务已重启)\n'
      else
        start-stop-daemon -S -q -b -m -p /run/filebrowser.pid -- \
          /usr/local/bin/filebrowser --root / --database /var/lib/filebrowser.db \
          --address 0.0.0.0 --port 8080 --password 'gopro-admin-2026' \
          >>/var/log/filebrowser.log 2>&1 || true
        printf 'fail: users update 失败 (详见 /var/log/filebrowser.log), 服务已拉起\n'
      fi
      ;;
    *) printf 'fail: target=root|fb\n' ;;
  esac
  ;;

svc)
  if [ -f /etc/alpine-release ]; then VAR=alpine; else VAR=debian; fi
  # rc 服务启停: 依次尝试候选名, 全失败返回 1
  rc_try() { # $1=act $2..=候选名
    act=$1; shift
    for n in "$@"; do
      if [ "$VAR" = "alpine" ]; then
        command -v rc-service >/dev/null 2>&1 || return 1
        rc-service "$n" "$act" >/dev/null 2>&1 && return 0
      else
        [ -x "/etc/init.d/$n" ] || continue
        "/etc/init.d/$n" "$act" >/dev/null 2>&1 && return 0
      fi
    done
    return 1
  }
  aria2_start() {
    command -v aria2c >/dev/null 2>&1 || return 1
    mkdir -p /var/lib/aria2
    start-stop-daemon -S -q -b -m -p /run/aria2.pid -- \
      aria2c --enable-rpc --rpc-listen-all --rpc-allow-origin-all \
      --dir=/var/lib/aria2 --max-concurrent-downloads=4 \
      >>/var/log/aria2.log 2>&1
  }
  case "$NAME:$ACT" in
    smb:start)   rc_try start smbd samba samba-server; rc_try start nmbd nmbd; true ;;
    smb:stop)    rc_try stop smbd samba samba-server; rc_try stop nmbd nmbd; kill_by_name smbd; kill_by_name nmbd; wait_gone smbd; wait_gone nmbd; true ;;
    smb:restart) rc_try restart smbd samba samba-server || { rc_try stop smbd samba; rc_try start smbd samba; }; true ;;
    dlna:start)  rc_try start minidlna || true ;;
    dlna:stop)   rc_try stop minidlna || true; kill_by_name minidlnad; wait_gone minidlnad; true ;;
    dlna:restart) rc_try restart minidlna || { rc_try stop minidlna; rc_try start minidlna; }; true ;;
    aria2:start) aria2_start || true ;;
    aria2:stop)  kill_by_name aria2c; wait_gone aria2c; [ -f /run/aria2.pid ] && rm -f /run/aria2.pid; true ;;
    aria2:restart) kill_by_name aria2c; wait_gone aria2c; aria2_start || true ;;
    *) printf 'fail: name=smb|dlna|aria2 act=start|stop|restart\n'; exit 0 ;;
  esac
  sleep 1
  case "$NAME" in
    smb)   pidof smbd   >/dev/null 2>&1 && printf 'smb: 运行中 (smbd)\n' || printf 'smb: 未运行\n' ;;
    dlna)  pidof minidlnad >/dev/null 2>&1 && printf 'dlna: 运行中 (minidlnad)\n' || printf 'dlna: 未运行\n' ;;
    aria2) pidof aria2c >/dev/null 2>&1 && printf 'aria2: 运行中\n' || printf 'aria2: 未运行\n' ;;
  esac
  ;;

*)
  printf 'usage: op=hostname|tz|ntp|ntp_run|led|passwd|svc\n'
  ;;
esac
exit 0
