#!/bin/sh
# Supertube Web API 完整测试脚本 — 任务④ 新功能验收 (WiFi/服务/日志/NTP时区/主机名/LED/改密)
#
# 用法 (设备上, root):
#   test_webapi                 # 跑全部
#   BASE=http://192.168.3.149 test_webapi   # 换个入口测 (默认 127.0.0.1)
#
# 设计原则:
#   * 非破坏: 不改密码、不真连/断 WiFi、hostname/tz/ntp 回写【当前值】(无损)、
#     服务只测 start (幂等) + aria2 完整 stop→start 往返
#   * HTTP 层实测: 走 lighttpd→CGI 全链路, 顺带验证 +x 权限
#   * SKIP 项 = 必须肉眼/人工的步骤, 结尾附 UI 手测清单
# 退出码 = FAIL 数 (0 = 全过)
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

BASE=${BASE:-http://127.0.0.1}
API="$BASE/api"
H='X-Desk: 1'
DOC=/var/www/localhost/htdocs
PASS=0; FAIL=0; SKIP=0

ok()   { PASS=$((PASS+1)); printf '  \033[32mPASS\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; }
skp()  { SKIP=$((SKIP+1)); printf '  \033[33mSKIP\033[0m %s\n' "$1"; }
hdr()  { printf '\n== %s ==\n' "$1"; }
cg()   { curl -s -m 25 "$@"; }            # 普通 GET
cx()   { curl -s -m 40 -H "$H" "$@"; }    # 带 X-Desk 的 GET

command -v curl >/dev/null 2>&1 || { echo "curl 不可用"; exit 2; }

hdr "0. 文件部署 (未部署先看 README 或 scp port/assets)"
miss=0
for f in "$DOC/api/wifi.sh" "$DOC/api/sys.sh" "$DOC/api/log.sh" "$DOC/api/status.sh" \
         "$DOC/index.html" "$DOC/desktop.js" "$DOC/desktop.css"; do
  if [ -f "$f" ]; then ok "存在 ${f#$DOC/}"; else bad "缺失 $f — 从电脑 scp 部署"; miss=1; fi
done
if [ "$miss" -eq 0 ]; then
  ax=1
  for f in "$DOC/api/wifi.sh" "$DOC/api/sys.sh" "$DOC/api/log.sh"; do
    [ -x "$f" ] || ax=0
  done
  [ "$ax" -eq 1 ] && ok "api 脚本均可执行 (+x)" || bad "api 脚本缺 +x → ssh 执行: chmod +x $DOC/api/*.sh"
  grep -q 'data-win="w-wifi"' "$DOC/index.html" 2>/dev/null && ok "index.html 含 WiFi 窗口" || bad "index.html 未更新"
  grep -q 'callApi' "$DOC/desktop.js" 2>/dev/null && ok "desktop.js 含新逻辑" || bad "desktop.js 未更新"
  grep -q 'logview' "$DOC/index.html" 2>/dev/null && ok "index.html 含日志窗口" || bad "index.html 缺日志窗口"
fi

hdr "1. HTTP 层 (lighttpd → CGI 全链路)"
for ep in "status.sh" "wifi.sh?op=status" "log.sh?op=dmesg&n=5" "sys.sh"; do
  code=$(curl -s -o /dev/null -w '%{http_code}' -m 15 "$API/$ep" 2>/dev/null)
  case "$ep" in
    sys.sh) # 写端点无头应403 (200 或 403 都证明 CGI 活着)
      [ "$code" = "403" ] && ok "sys.sh 无头 → 403 (CGI 活)" || bad "sys.sh 期望403 得到 '$code'"
      ;;
    *)
      [ "$code" = "200" ] && ok "${ep%%\?*} → 200" || bad "$ep → HTTP ${code:-curl失败} (文件缺? +x缺? lighttpd 挂?)"
      ;;
  esac
done

hdr "2. status.sh — JSON 字段 (新功能数据源)"
S=$(cg "$API/status.sh")
echo "$S" | grep -q '^{"hostname"' && ok "JSON 头合法" || bad "输出异常: $(echo "$S" | head -c 120)"
for pat in '"swap_total":[0-9]' '"swap_used":[0-9]' '"tz":"' '"ntp_servers":"' '"svc":{' '"up_state":"' '"disk_dev":"' '"disk_label":"' '"disk_fst":"' '"parked_drv":[0-9]'; do
  echo "$S" | grep -q "$pat" && ok "字段 $pat" || bad "缺字段 $pat"
done
CURH=$(echo "$S" | sed -n 's/.*"hostname":"\([^"]*\)".*/\1/p')
CURT=$(echo "$S" | sed -n 's/.*"tz":"\([^"]*\)".*/\1/p')
CURN=$(echo "$S" | sed -n 's/.*"ntp_servers":"\([^"]*\)".*/\1/p')

hdr "3. log.sh — 五个日志源"
for op in dmesg sys ntp upgrade web; do
  R=$(cg "$API/log.sh?op=$op&n=5")
  if [ -n "$R" ] && ! echo "$R" | grep -q '^unknown op'; then
    ok "log op=$op ($(echo "$R" | wc -l) 行)"
  else
    bad "log op=$op → '$R'"
  fi
done
R=$(cg "$API/log.sh?op=bogus")
echo "$R" | grep -q 'unknown op' && ok "非法 op 拒绝" || bad "非法 op 未挡: $R"
R=$(cg "$API/log.sh?op=dmesg&n=abc")
[ -n "$R" ] && ok "非法 n 兜底 (默认300行)" || bad "n=abc 空输出"

hdr "4. wifi.sh — 只读 + 校验 (不真连网)"
R=$(cg "$API/wifi.sh?op=status")
echo "$R" | grep -q '"state":"' && ok "status JSON state=$(echo "$R" | sed -n 's/.*"state":"\([^"]*\)".*/\1/p')" || bad "status: $R"
R=$(cx "$API/wifi.sh?op=scan")
case "$R" in
  *scan-failed*|*no-interface*|*403*) bad "scan → $R" ;;
  *) n=$(echo "$R" | grep -c '|'); [ "$n" -gt 0 ] && ok "scan 发现 $n 个网络" || bad "scan 空结果: $R" ;;
esac
R=$(cg "$API/wifi.sh?op=connect&ssid=x")
echo "$R" | grep -q '403' && ok "connect 无 X-Desk → 403" || bad "无头未挡: $R"
R=$(cx "$API/wifi.sh?op=connect&ssid=")
echo "$R" | grep -q 'SSID 为空' && ok "空 SSID 拒绝" || bad "空SSID: $R"
R=$(cx "$API/wifi.sh?op=connect&ssid=TestAP&pass=123")
echo "$R" | grep -q '至少 8 位' && ok "短密码拒绝 (未动 supplicant)" || bad "短密码: $R"
skp "connect 真连 / disconnect 断开 → UI 手测 (填你的真实 SSID)"

hdr "5. sys.sh — 鉴权与参数校验 (可逆操作)"
for q in "op=hostname&value=x" "op=tz&zone=UTC" "op=ntp&servers=a.com" "op=ntp_run" \
         "op=led&preset=off" "op=passwd&target=root&pass=12345678" "op=svc&name=smb&act=start"; do
  R=$(cg "$API/sys.sh?$q")
  echo "$R" | grep -q '403' && ok "无头403: ${q%%&*}" || bad "无头未挡: $q → $R"
done
R=$(cx "$API/sys.sh?op=bogus")
echo "$R" | grep -q 'usage' && ok "非法 op 回 usage" || bad "usage: $R"

# 主机名: 非法拒绝 + 当前值回写 (无损)
R=$(cx "$API/sys.sh?op=hostname&value=bad_host!")
echo "$R" | grep -q 'fail' && ok "非法主机名拒绝" || bad "非法主机名: $R"
if [ -n "$CURH" ]; then
  R=$(cx "$API/sys.sh?op=hostname&value=$CURH")
  echo "$R" | grep -q 'hostname →' && ok "主机名回写当前值 ($CURH)" || bad "回写: $R"
else
  skp "hostname 回写 (当前值解析为空)"
fi

# 时区: 非法拒绝 + 当前值回写 (无损)
R=$(cx "$API/sys.sh?op=tz&zone=No/SuchZone")
echo "$R" | grep -q 'fail' && ok "非法时区拒绝" || bad "非法时区: $R"
if [ -n "$CURT" ]; then
  R=$(cx "$API/sys.sh?op=tz&zone=$CURT")
  echo "$R" | grep -q 'timezone →' && ok "时区回写当前值 ($CURT)" || bad "回写: $R"
else
  skp "tz 回写 (当前值解析为空)"
fi

# NTP: 注入拒绝 + 当前列表回写 (无损) + 手动校时触发
R=$(cx "$API/sys.sh?op=ntp&servers=bad;rm-x")
echo "$R" | grep -q 'fail' && ok "非法NTP列表拒绝 (含分号)" || bad "非法NTP: $R"
if [ -n "$CURN" ]; then
  R=$(cx "$API/sys.sh?op=ntp&servers=$CURN")
  echo "$R" | grep -q '已保存' && ok "NTP列表回写 ($CURN)" || bad "回写: $R"
else
  skp "NTP 回写 (当前列表为空 — 可在 UI 填 servers.com 再复测)"
fi
R=$(cx "$API/sys.sh?op=ntp_run")
echo "$R" | grep -q '校时已启动' && ok "ntp_run 异步触发 (结果见 日志→校时)" || bad "ntp_run: $R"

# LED: 白灯两态 (on/off), 越界/非法拒绝 + 全灭实测 (无害, 肉眼可验)
R=$(cx "$API/sys.sh?op=led&state=on&id=99")
echo "$R" | grep -q 'fail' && ok "LED id 越界拒绝" || bad "LED id: $R"
R=$(cx "$API/sys.sh?op=led&state=bogus&id=all")
echo "$R" | grep -q 'fail' && ok "LED 非法 state 拒绝" || bad "LED state: $R"
if [ -e /sys/class/led_status_set/status_set ]; then
  R=$(cx "$API/sys.sh?op=led&state=off&id=all")
  echo "$R" | grep -q 'LED all' && ok "LED 全灭指令已发 (肉眼: 灯应灭)" || bad "LED off: $R"
  skp "LED 点亮/单灯 → UI 手测 (肉眼确认 id 映射)"
else
  skp "LED sysfs 不存在"
fi

# 升级状态确认 (仅清 done, 不动 running/failed)
R=$(cx "$API/sys.sh?op=upclear")
echo "$R" | grep -q 'acked' && ok "upclear 确认可用" || bad "upclear: $R"

# 服务: start 幂等 + aria2 完整往返 + 非法名拒绝
for n in smb dlna aria2; do
  R=$(cx "$API/sys.sh?op=svc&name=$n&act=start")
  echo "$R" | grep -q '运行中' && ok "svc $n start → 运行中" || bad "svc $n start: $R"
done
R=$(cx "$API/sys.sh?op=svc&name=aria2&act=stop")
echo "$R" | grep -q '未运行' && ok "aria2 stop → 未运行" || bad "aria2 stop: $R"
sleep 1
R=$(cx "$API/sys.sh?op=svc&name=aria2&act=start")
echo "$R" | grep -q '运行中' && ok "aria2 start → 重启往返 ✓" || bad "aria2 重启: $R"
R=$(cx "$API/sys.sh?op=svc&name=bogus&act=start")
echo "$R" | grep -q 'fail' && ok "非法服务名拒绝" || bad "非法服务名: $R"

# 改密: 仅校验拒绝 (绝不真改)
R=$(cx "$API/sys.sh?op=passwd&target=root&pass=123")
echo "$R" | grep -q '至少 8 位' && ok "root 短密码拒绝" || bad "root 短密码: $R"
R=$(cx "$API/sys.sh?op=passwd&target=fb&pass=12345678901")
echo "$R" | grep -q '至少 12 位' && ok "filebrowser 短密码拒绝" || bad "fb 短密码: $R"
skp "passwd 真改密 → UI 手测 (改了记新密码)"

hdr "6. swap 批改动 (27f36a6)"
SWT=$(echo "$S" | sed -n 's/.*"swap_total":\([0-9]*\).*/\1/p')
case "$SWT" in
  ''|*[!0-9]*) bad "swap_total 解析失败: '$SWT'" ;;
  *) if [ "$SWT" -ge 2000000 ]; then
       ok "swap 2048M 已生效 ($SWT kB)"
     elif [ "$SWT" -gt 0 ]; then
       skp "swap 仍为 $((SWT/1024))M — 新 rootfs 升级后复测"
     else
       bad "swap_total=0 (无交换)"
     fi ;;
esac

hdr "7. transcode.sh — 列表/鉴权/提交校验 (不真转码)"
r=$(curl -s -m 15 "$API/transcode.sh?op=list"); case "$r" in *'"files"'*) ok "transcode list JSON" ;; *) bad "transcode list 异常: $(printf '%s' "$r" | head -c 120)" ;; esac
r=$(curl -s -m 15 "$API/transcode.sh?op=jobs"); case "$r" in *'"jobs"'*) ok "transcode jobs JSON" ;; *) bad "transcode jobs 异常: $(printf '%s' "$r" | head -c 120)" ;; esac
r=$(curl -s -m 15 "$API/transcode.sh?op=submit&file=nope.mp4"); case "$r" in *403*) ok "submit 无 X-Desk 被拒 (403)" ;; *) bad "submit 未鉴权异常: $r" ;; esac
r=$(cx "$API/transcode.sh?op=submit&file=__nope_missing__.mp4"); case "$r" in fail*) ok "submit 不存在文件被拒" ;; *) bad "submit 校验异常: $r" ;; esac
r=$(cx "$API/transcode.sh?op=submit&file=..%2Fetc%2Fpasswd"); case "$r" in fail*) ok "submit 路径穿越被拒" ;; *) bad "submit 穿越校验异常: $r" ;; esac
r=$(cx "$API/transcode.sh?op=cancel&id=bad"); case "$r" in fail*) ok "cancel 坏 id 被拒" ;; *) bad "cancel 校验异常: $r" ;; esac

hdr "8. storage.sh — 可移动存储列表/鉴权/设备校验 (不真挂载/弹出)"
r=$(curl -s -m 15 "$API/storage.sh?op=list"); case "$r" in *'"disks"'*) ok "storage list JSON (disks 数组)" ;; *) bad "storage list 异常: $(printf '%s' "$r" | head -c 120)" ;; esac
grep -q 'find_rootdev' "$DOC/api/storage.sh" 2>/dev/null && grep -q 'is_root_disk' "$DOC/api/storage.sh" 2>/dev/null && grep -q 'is_root_source' "$DOC/api/storage.sh" 2>/dev/null && ok "storage.sh 为新版 (ROOTDEV 推导+根源直判)" || bad "storage.sh 非新版 — 下载未生效? (grep find_rootdev/is_root_disk/is_root_source 应有命中)"
ROOTSRC=$(awk '$2=="/"{s=$1} END{print s}' /proc/mounts)
case "$ROOTSRC" in
  /dev/*) ROOTDISK=$(printf '%s' "${ROOTSRC##*/}" | sed 's/[0-9]*$//; s/p$//') ;;
  *) _mp=$(awk '$2=="/"{o=$4} END{print o}' /proc/mounts | tr ',' '\n' | sed -n 's/^[a-z]*dir=//p' | head -n1 | cut -d: -f1)
     [ -z "$ROOTDISK" ] && ROOTDISK=$(awk -v mp="$_mp" '$2==mp{print $1; exit}' /proc/mounts | sed 's|.*/||; s/[0-9]*$//; s/p$//') ;;
esac
[ -n "$ROOTDISK" ] || ROOTDISK=$ROOTSRC
case "$r" in *'"dev":"'"$ROOTDISK"'","model"'*) bad "系统盘 $ROOTDISK 仍在可移动列表 (ROOTDEV 推导失效?)" ;; *) ok "系统盘 $ROOTDISK 已排除出可移动列表" ;; esac
r=$(curl -s -m 15 "$API/storage.sh?op=mount&dev=sdb1"); case "$r" in *403*) ok "mount 无 X-Desk 被拒 (403)" ;; *) bad "mount 未鉴权异常: $r" ;; esac
r=$(curl -s -m 15 "$API/storage.sh?op=eject&dev=sdb"); case "$r" in *403*) ok "eject 无 X-Desk 被拒 (403)" ;; *) bad "eject 未鉴权异常: $r" ;; esac
r=$(cx "$API/storage.sh?op=mount&dev=..%2Fetc%2Fpasswd"); case "$r" in fail*) ok "mount 路径穿越/非法设备名被拒" ;; *) bad "mount 校验异常: $r" ;; esac
r=$(cx "$API/storage.sh?op=eject&dev=sdb1"); case "$r" in fail*) ok "eject 拒绝分区名 (需整盘)" ;; *) bad "eject 校验异常: $r" ;; esac
r=$(cx "$API/storage.sh?op=mount&dev=zz9"); case "$r" in fail*) ok "mount 不存在设备被拒" ;; *) bad "mount 不存在设备异常: $r" ;; esac

hdr "9. fblogin.sh — 代理自动登录令牌"
code=$(curl -s -o /dev/null -w '%{http_code}' -m 15 "$BASE/fb/" 2>/dev/null)
[ "$code" = "200" ] && ok "/fb 代理 → 200 (lighttpd mod_proxy + filebrowser --baseURL /fb)" || bad "/fb 代理异常 HTTP ${code:-curl失败} (mod_proxy 未加载? filebrowser 未带 --baseURL /fb?)"
r=$(curl -s -m 15 "$API/fblogin.sh"); case "$r" in *403*) ok "fblogin 无 X-Desk 被拒 (403)" ;; *) bad "fblogin 未鉴权异常: $r" ;; esac
r=$(cx "$API/fblogin.sh"); case "$r" in *'"token"'*) ok "fblogin 取令牌成功 (代理免登录可用)" ;; *'自动登录失败'*) skp "fblogin 自动登录失败 — 密码副本失效 (曾在 filebrowser 内改密? 在桌面重设一次即可)" ;; *) bad "fblogin 异常: $(printf '%s' "$r" | head -c 120)" ;; esac

hdr "结果"
printf 'PASS=%s  FAIL=%s  SKIP=%s\n' "$PASS" "$FAIL" "$SKIP"
if [ "$FAIL" -eq 0 ]; then
  cat <<'CHK'

自动化部分全过 ✓ 以下为 UI 手测清单 (浏览器强刷 Ctrl+F5 后逐项):
  [ ] 桌面出现新图标: WiFi / 日志
  [ ] WiFi: 扫描 → 选 SSID → 输密码 → 状态变「已连接 ✓」+ IP
  [ ] WiFi: 断开 → 状态变「已断开」; 重启设备 → 自动重连 (持久化)
  [ ] 日志: 五个页签都能刷; dmesg 页能看到 cfg80211 良性警告
  [ ] 系统管理: 服务开关三键状态翻转正确
  [ ] 系统管理: 改主机名 → 顶栏/新 SSH 会话生效
  [ ] 系统管理: 选时区应用 → 状态区刷新后时钟正确
  [ ] 系统管理: LED 全部点亮 → 全部熄灭 (肉眼)
  [ ] 系统管理: 立即校时 → 日志→校时 出现「校时后」新时间
  [ ] 改密两项真跑一遍 (记住新密码)
  [ ] 转码: 文件管理上传 MP4 到 /var/lib/transcode/inbox → 转码页提交 → 状态变完成 → 产物 .transcoded.mp4 可下载播放; 观察 LED 跑马灯→全亮
  [ ] 可移动存储: 插 U 盘 → 右侧栏「存储 (/ )」下方出现磁盘块 (型号/卷标/分区/类型/用量条); 点分区 → 挂载并进入文件管理对应目录; 点「弹出」→ 安全弹出后该块消失、实物可拔
  [ ] 文件管理免登录: 点桌面「文件管理」或右侧盘符 → 直达目录、不再要求 filebrowser 密码 (经 80 端口 /fb 代理自动登录; 直连 :8080/fb 仍需密码)
  [ ] SD/USB 灯: 插入常亮、读写闪烁、拔出熄灭 (led-loop v4)
CHK
else
  echo "✗ 有 $FAIL 项失败 — 按 FAIL 行排查 (最常见: 未部署 / 缺 +x / lighttpd 未起)"
fi
[ "$FAIL" -gt 255 ] && FAIL=255
exit "$FAIL"
