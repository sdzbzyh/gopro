#!/bin/sh
# Supertube 桌面 — 日志查看 API (只读, 免鉴权头)
#   op=dmesg|sys|ntp|upgrade|web   n=尾部行数 (1..1000, 默认 300)
printf 'Content-Type: text/plain; charset=utf-8\r\n\r\n'
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

OP="dmesg"; N="300"
old_IFS=$IFS; IFS='&'
for kv in $QUERY_STRING; do
  case "$kv" in
    op=*) OP=${kv#op=} ;;
    n=*)  N=${kv#n=} ;;
  esac
done
IFS=$old_IFS
case "$N" in ''|*[!0-9]*) N=300 ;; esac
[ "$N" -ge 1 ] 2>/dev/null || N=300
[ "$N" -le 1000 ] 2>/dev/null || N=1000

case "$OP" in
  dmesg)
    dmesg 2>/dev/null | tail -n "$N"
    ;;
  sys)
    found=0
    for f in /var/log/messages /var/log/sys.log /var/log/kern.log; do
      if [ -f "$f" ]; then tail -n "$N" "$f"; found=1; break; fi
    done
    [ "$found" -eq 1 ] || echo "无系统日志文件"
    ;;
  ntp)
    if [ -f /var/log/ntp.log ]; then tail -n "$N" /var/log/ntp.log; else echo "暂无校时日志"; fi
    ;;
  upgrade)
    if [ -f /var/tmp/sysupgrade.log ]; then tail -n "$N" /var/tmp/sysupgrade.log; else echo "暂无升级日志"; fi
    ;;
  web)
    if [ -f /var/log/lighttpd/error.log ]; then tail -n "$N" /var/log/lighttpd/error.log; else echo "暂无 Web 错误日志"; fi
    ;;
  *)
    echo "unknown op: $OP (dmesg|sys|ntp|upgrade|web)"
    ;;
esac
exit 0
