#!/bin/sh
# Supertube 桌面 — filebrowser 自动登录 (桌面 :80 代理 /fb 免登录直达用)
#   无参数; 需 X-Desk 头 (桌面信任模型 + 自定义头触发 CSRF 预检)
#   密码来源: /etc/gopro/filebrowser.pw (root-only 0600; 构建期写入默认密码,
#             桌面「改文件管理密码」经 sys.sh 同步更新)。若_admin 密码在
#             filebrowser 界面内改过, 副本失效 → 回 fail JSON, 前端退回登录页。
#   依次尝试 POST /fb/api/login (baseurl 形态) → /api/login (根形态),
#   成功输出 {"token":"<JWT>"} (前端预置 localStorage 后打开代理页)。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
[ "${HTTP_X_DESK:-}" = "1" ] || { printf 'Content-Type: text/plain\r\nStatus: 403 Forbidden\r\n\r\n403 forbidden (missing X-Desk)\n'; exit 0; }
printf 'Content-Type: application/json\r\n\r\n'

PWFILE=${FB_PWFILE:-/etc/gopro/filebrowser.pw}
FBADDR=${FBADDR:-127.0.0.1:8080}
PASS=$(cat "$PWFILE" 2>/dev/null | tr -d '\r\n')
[ -n "$PASS" ] || PASS='gopro-admin-2026'
jesc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
BODY="{\"username\":\"admin\",\"password\":\"$(jesc "$PASS")\"}"

try_login() { # $1=path → 原始响应 (失败为空/错误页)
  if command -v curl >/dev/null 2>&1; then
    curl -s -m 5 -H 'Content-Type: application/json' -H "Origin: http://$FBADDR" -d "$BODY" "http://$FBADDR$1" 2>/dev/null
  else
    wget -qO- -T 5 --header='Content-Type: application/json' --header="Origin: http://$FBADDR" --post-data="$BODY" "http://$FBADDR$1" 2>/dev/null
  fi
}
norm_tok() { # 响应 → JWT (兼容纯文本令牌与 {"token":...} 两种形态)
  case "$1" in
    *'"token"'*) printf '%s' "$1" | sed -n 's/.*"token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1 ;;
    *) printf '%s' "$1" ;;
  esac
}
TOK=$(norm_tok "$(try_login /fb/api/login)")
case "$TOK" in eyJ*.*.*) : ;;
  *) TOK=$(norm_tok "$(try_login /api/login)") ;;
esac
case "$TOK" in
  eyJ*.*.*) printf '{"token":"%s"}\n' "$(jesc "$TOK")" ;;
  *) printf '{"fail":"自动登录失败 (密码副本可能已失效; 若在 filebrowser 界面内改过密码, 请在桌面系统管理里重设一次)"}\n' ;;
esac
exit 0
