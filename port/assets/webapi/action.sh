#!/bin/sh
# Supertube 桌面 — 动作 API (关机/重启/在线升级)
# 鉴权: 要求自定义头 X-Desk: 1 — 浏览器跨站 <img>/<form> 不会携带, 防 CSRF 误触;
# 局域网信任模型 (与 filebrowser admin 同级), 不要暴露到公网。
printf 'Content-Type: text/plain\r\n\r\n'
[ "${HTTP_X_DESK:-}" = "1" ] || { printf '403 forbidden (missing X-Desk)\n'; exit 0; }

OP=""
old_IFS=$IFS; IFS='&'
for kv in $QUERY_STRING; do
  case "$kv" in op=*) OP=${kv#op=} ;; esac
done
IFS=$old_IFS
API_DIR=$(dirname "$0")

# 后台分离: 子 shell 里 setsid, 确保 CGI 退出后动作仍存活且 stdout 不占管道
spawn() { ( setsid sh "$@" </dev/null >>/var/tmp/webapi.log 2>&1 & ) 2>/dev/null || ( "$@" </dev/null >/dev/null 2>&1 & ); }

case "$OP" in
  poweroff)
    printf 'poweroff scheduled\n'
    ( setsid sh -c 'sleep 1; poweroff' </dev/null >/dev/null 2>&1 & ) 2>/dev/null \
      || ( sleep 1; poweroff ) </dev/null >/dev/null 2>&1 &
    ;;
  reboot)
    printf 'reboot scheduled\n'
    ( setsid sh -c 'sleep 1; reboot' </dev/null >/dev/null 2>&1 & ) 2>/dev/null \
      || ( sleep 1; reboot ) </dev/null >/dev/null 2>&1 &
    ;;
  upgrade)
    ST=$(cat /var/tmp/sysupgrade.state 2>/dev/null || echo idle)
    if [ "$ST" = "running" ]; then printf 'already running\n'; exit 0; fi
    rm -f /var/tmp/sysupgrade.state /var/tmp/sysupgrade.log
    printf 'upgrade started\n'
    ( setsid sh "$API_DIR/upgrade.sh" </dev/null >>/var/tmp/sysupgrade.log 2>&1 & ) 2>/dev/null \
      || ( sh "$API_DIR/upgrade.sh" </dev/null >/dev/null 2>&1 & )
    ;;
  *)
    printf 'bad request\n'
    ;;
esac
exit 0
