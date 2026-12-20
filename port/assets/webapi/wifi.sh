#!/bin/sh
# Supertube 桌面 — WiFi API
#   op=status  只读 (状态查询)
#   op=scan / connect / disconnect  写操作, 需 X-Desk 头 (防 CSRF)
# 持久化: connect 写 /etc/wpa_supplicant/wpa_supplicant.conf;
#   Alpine 开机由 /etc/local.d/wifi.start 按需重连, Debian 由 /etc/rc.local 同逻辑。
printf 'Content-Type: text/plain\r\n\r\n'
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

OP=""; SSID=""; PASS=""
old_IFS=$IFS; IFS='&'
for kv in $QUERY_STRING; do
  case "$kv" in
    op=*)   OP=${kv#op=} ;;
    ssid=*) SSID=${kv#ssid=} ;;
    pass=*) PASS=${kv#pass=} ;;
  esac
done
IFS=$old_IFS
urldec() { printf '%b' "$(printf '%s' "$1" | sed 's/+/ /g; s/%/\\x/g')"; }
SSID=$(urldec "$SSID"); PASS=$(urldec "$PASS")

json_esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

IF=$(iw dev 2>/dev/null | awk '$1=="Interface"{print $2; exit}')
STATEF=/var/tmp/wifi.state

# 杀掉绑定指定网卡的 DHCP 客户端 (按网卡名匹配, 只动该网卡, 不碰 eth0)
kill_dhcp_on() {
  for p in $(pidof udhcpc 2>/dev/null) $(pidof dhclient 2>/dev/null); do
    if tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -qE "(^|[[:space:]])$1([[:space:]]|$)"; then
      kill "$p" 2>/dev/null || true
    fi
  done
}

case "$OP" in
status)
  if [ -z "$IF" ]; then
    printf '{"state":"nointerface","ssid":"","ip":"","rssi":"","iface":"","last":""}\n'
    exit 0
  fi
  ip=$(ip addr show "$IF" 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1)
  [ -n "$ip" ] || ip=""
  last=$(cat "$STATEF" 2>/dev/null || echo "")
  state="disabled"; ssid=""; rssi=""
  case "$last" in
    connecting) state="connecting" ;;
  esac
  if pidof wpa_supplicant >/dev/null 2>&1; then
    cli=$(wpa_cli -i "$IF" status 2>/dev/null)
    st=$(printf '%s\n' "$cli" | awk -F= '/^wpa_state=/{print $2; exit}')
    ssid=$(printf '%s\n' "$cli" | awk -F= '/^ssid=/{sub(/^[^=]*=/,""); print; exit}')
    r=$(wpa_cli -i "$IF" signal_poll 2>/dev/null | awk -F= '/^RSSI=/{print $2; exit}')
    [ -n "$r" ] && rssi="$r"
    case "$st" in
      COMPLETED)                     state="connected" ;;
      SCANNING|ASSOCIATING|AUTHENTICATING|4WAY_HANDSHAKE|GROUP_HANDSHAKE|CONNECTING)
                                     [ "$state" = "connecting" ] || state="connecting" ;;
      *)                             [ "$state" = "connecting" ] || state="idle" ;;
    esac
  fi
  case "$last" in failed\|*) state="failed" ;; esac
  printf '{"state":"%s","ssid":"%s","ip":"%s","rssi":"%s","iface":"%s","last":"%s"}\n' \
    "$state" "$(json_esc "$ssid")" "$ip" "$rssi" "$IF" "$(json_esc "$last")"
  ;;

scan)
  [ "${HTTP_X_DESK:-}" = "1" ] || { printf '403 forbidden (missing X-Desk)\n'; exit 0; }
  [ -n "$IF" ] || { printf 'no-interface\n'; exit 0; }
  ip link set "$IF" up 2>/dev/null || true
  out=$(iw dev "$IF" scan 2>/dev/null)
  [ -n "$out" ] || { printf 'scan-failed\n'; exit 0; }
  printf '%s\n' "$out" | awk '
    BEGIN{ sec = "open" }
    function flush() {
      if (ssid != "" || sig != "" || freq != "") {
        if (ssid == "") ssid = "(隐藏)";
        gsub(/\|/, "/", ssid);
        printf "%s|%s|%s|%s\n", ssid, sig, freq, sec;
      }
      ssid=""; sig=""; freq=""; sec="open";
    }
    /^BSS /{ flush(); next }
    /^[ \t]*SSID: /{ ssid = $0; sub(/^[ \t]*SSID: /, "", ssid) }
    /^[ \t]*signal: /{ sig = $2 }
    /^[ \t]*freq: /{ freq = $2 }
    /^[ \t]*capability: /{ if ($0 ~ /Privacy/) sec = "wep" }
    /^[ \t]*WPA:/{ if (sec == "open" || sec == "wep") sec = "wpa" }
    /^[ \t]*RSN:/{ sec = "wpa2" }
    END{ flush() }
  ' | sort -t'|' -k2 -rn
  ;;

connect)
  [ "${HTTP_X_DESK:-}" = "1" ] || { printf '403 forbidden (missing X-Desk)\n'; exit 0; }
  [ -n "$IF" ] || { printf 'fail: 无无线网卡\n'; exit 0; }
  [ -n "$SSID" ] || { printf 'fail: SSID 为空\n'; exit 0; }
  # 消毒: 去引号/反斜杠/控制符, 防注入 wpa 配置
  SSID=$(printf '%s' "$SSID" | tr -d '"\\'"'"'\n\r\t' | cut -c1-32)
  [ -n "$SSID" ] || { printf 'fail: SSID 非法\n'; exit 0; }
  if [ -n "$PASS" ]; then
    PASS=$(printf '%s' "$PASS" | tr -d '"\\'"'"'\n\r' | cut -c1-63)
    if [ "${#PASS}" -lt 8 ]; then printf 'fail: WiFi 密码至少 8 位\n'; exit 0; fi
    NET="    psk=\"$PASS\""
  else
    NET="    key_mgmt=NONE"
  fi
  # 先停老 supplicant (旧系统 OpenRC 管的也要停, 防抢 nl80211/回写配置), 再写 conf
  rc-service wpa_supplicant stop >/dev/null 2>&1 || true
  for p in $(pidof wpa_supplicant 2>/dev/null); do kill "$p" 2>/dev/null || true; done
  sleep 1
  mkdir -p /etc/wpa_supplicant
  cat > /etc/wpa_supplicant/wpa_supplicant.conf <<EOC
ctrl_interface=/var/run/wpa_supplicant
update_config=1
ap_scan=1
network={
    ssid="$SSID"
$NET
}
EOC
  printf 'connecting' > "$STATEF"
  ip link set "$IF" up 2>/dev/null || true
  # 异步: 关联 + DHCP 最长 ~30s, 结果写状态文件, 前端轮询 status
  (
    set +e
    mkdir -p /var/run/wpa_supplicant 2>/dev/null   # ctrl 目录 (重启后 /run 是空 tmpfs)
    rm -f "/var/run/wpa_supplicant/$IF" 2>/dev/null   # 旧实例残留 control socket
    command -v wpa_supplicant >/dev/null 2>&1 || { printf 'failed|无 wpa_supplicant' > "$STATEF"; exit 1; }
    command -v wpa_cli >/dev/null 2>&1 || { printf 'failed|无 wpa_cli' > "$STATEF"; exit 1; }
    rm -f /var/tmp/wpa.log
    # 不用 -f: 让 wpa 默认打 stderr, shell 重定向兜住全部输出 (含 fork 前的报错)
    wpa_supplicant -B -i "$IF" -c /etc/wpa_supplicant/wpa_supplicant.conf >>/var/tmp/wpa.log 2>&1
    if [ $? -ne 0 ]; then
      printf 'failed|wpa_supplicant 启动失败: %s' "$(tail -c 160 /var/tmp/wpa.log 2>/dev/null | tr '\n' ' ')" > "$STATEF"; exit 1
    fi
    # -B 父进程返回 0 不代表守护进程活着 → 2s 后活性检查, 秒退带出 log 尾巴
    sleep 2
    if ! pidof wpa_supplicant >/dev/null 2>&1; then
      printf 'failed|supplicant 秒退(%sB): %s' \
        "$(wc -c < /var/tmp/wpa.log 2>/dev/null || echo 0)" \
        "$(tail -c 200 /var/tmp/wpa.log 2>/dev/null | tr '\n' ' ')" > "$STATEF"
      exit 1
    fi
    i=0; st=""; seen=""
    while [ $i -lt 25 ]; do
      st=$(wpa_cli -i "$IF" status 2>/dev/null | awk -F= '/^wpa_state=/{print $2; exit}')
      [ -n "$st" ] && seen=1
      if [ "$st" = "COMPLETED" ]; then break; fi
      sleep 1; i=$((i+1))
    done
    if [ "$st" != "COMPLETED" ]; then
      if [ -z "$seen" ]; then
        printf 'failed|wpa_cli 连不上 supplicant (%s) log:%s' \
          "$(pidof wpa_supplicant >/dev/null 2>&1 && echo 活 || echo 死)" \
          "$(tail -c 160 /var/tmp/wpa.log 2>/dev/null | tr '\n' ' ')" > "$STATEF"
      else
        printf 'failed|连接超时 (wpa_state=%s, 检查密码/信号)' "${st:-unknown}" > "$STATEF"
      fi
      exit 1
    fi
    kill_dhcp_on "$IF"
    sleep 1
    # DHCP: Alpine 有 udhcpc; Debian busybox 无符号链接 → busybox udhcpc / dhclient 回退
    udhcpc -i "$IF" -n -q -t 5 -T 3 >/dev/null 2>&1 \
      || busybox udhcpc -i "$IF" -n -q -t 5 -T 3 >/dev/null 2>&1 \
      || dhclient "$IF" >/dev/null 2>&1 \
      || true
    ipx=$(ip addr show "$IF" 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1)
    if [ -n "$ipx" ]; then
      printf 'connected|%s' "$ipx" > "$STATEF"
    else
      printf 'connected|no-dhcp' > "$STATEF"
    fi
  ) >/dev/null 2>&1 &
  printf 'connect started: ssid=%s\n' "$SSID"
  ;;

disconnect)
  [ "${HTTP_X_DESK:-}" = "1" ] || { printf '403 forbidden (missing X-Desk)\n'; exit 0; }
  printf 'disconnected' > "$STATEF"
  for p in $(pidof wpa_supplicant 2>/dev/null); do kill "$p" 2>/dev/null || true; done
  [ -n "$IF" ] && kill_dhcp_on "$IF"
  printf 'disconnected\n'
  ;;

*)
  printf 'usage: op=status|scan|connect|disconnect\n'
  ;;
esac
exit 0
