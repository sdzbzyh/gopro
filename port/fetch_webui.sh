#!/usr/bin/env bash
# fetch_webui.sh <rootfs目录> <webroot目录> — 下载 Web 界面资产到 rootfs (尽力而为, 失败不致命)
#   - aria2 Web 前端: 优先 AriaNg, 失败回退 webui-aria2 (纯静态, 由 lighttpd 托管, 端口 80)
#   - filebrowser 文件管理器: 单二进制 → <rootfs>/usr/local/bin/filebrowser (端口 8080)
# 依赖: curl, python3, tar (unzip 可选, 缺失时用 python3 zipfile)
set -u
[ $# -eq 2 ] || { echo "用法: $0 <rootfs> <webroot>" >&2; exit 1; }
ROOTFS="$1"; WEBROOT="$2"
mkdir -p "$WEBROOT" "$ROOTFS/usr/local/bin"

# jget <release-api-url> <资产名正则> — 输出匹配的 browser_download_url, 无匹配输出空
jget() {
  curl -fsSL --max-time 30 -H 'Accept: application/vnd.github+json' "$1" 2>/dev/null \
  | python3 -c '
import json, sys, re
try:
    pat = re.compile(sys.argv[1])
    data = json.load(sys.stdin)
    urls = [a["browser_download_url"] for a in data.get("assets", []) if pat.search(a.get("name", ""))]
    print(urls[0] if urls else "")
except Exception:
    pass
' "$2" 2>/dev/null || true
}

# extract_zip <zip> <目标目录> — 解压并保证 index.html 落在目标目录顶层
extract_zip() {
  local zip="$1" dest="$2" tmp
  tmp="$(mktemp -d)"
  if command -v unzip >/dev/null 2>&1; then
    unzip -q "$zip" -d "$tmp" 2>/dev/null || true
  else
    python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$zip" "$tmp" 2>/dev/null || true
  fi
  local idx
  idx="$(find "$tmp" -maxdepth 3 -name index.html 2>/dev/null | head -n1)"
  if [ -n "$idx" ]; then
    cp -a "$(dirname "$idx")"/. "$dest"/
    rm -rf "$tmp"; return 0
  fi
  rm -rf "$tmp"; return 1
}

# ---------- aria2 Web UI ----------
# AriaNg 是纯静态站 (AllInOne.zip, 无架构之分); 仓库为 mayswind/AriaNg (注意大小写)
GOT_UI=0
tmp="$(mktemp -d)"
# 首选固定版直链: 不占 api.github.com 无鉴权限额 (CI 限流曾致 aria/ 缺失 -> 内容验收失败)
if curl -fsSL --retry 3 --max-time 60 -o "$tmp/ui.zip" \
     "https://github.com/mayswind/AriaNg/releases/download/1.3.15/AriaNg-1.3.15-AllInOne.zip" \
   && extract_zip "$tmp/ui.zip" "$WEBROOT"; then
  echo "[webui] AriaNg 1.3.15 (直链) -> $WEBROOT"; GOT_UI=1
fi
if [ "$GOT_UI" -eq 0 ]; then
  URL="$(jget https://api.github.com/repos/mayswind/AriaNg/releases/latest 'AllInOne\.zip$')"
  [ -n "$URL" ] || URL="$(jget https://api.github.com/repos/mayswind/AriaNg/releases/latest '^AriaNg-[0-9][^/]*\.zip$')"
  if [ -n "$URL" ] && curl -fsSL --retry 3 --max-time 60 -o "$tmp/ui.zip" "$URL" \
     && extract_zip "$tmp/ui.zip" "$WEBROOT"; then
    echo "[webui] AriaNg (API 后备) -> $WEBROOT"; GOT_UI=1
  fi
fi
if [ "$GOT_UI" -eq 0 ]; then
  # 回退: webui-aria2 (原 aria2/webui-aria2 已迁移至 ziahamza/webui-aria2)
  if curl -fsSL --retry 3 --max-time 60 -o "$tmp/w.zip" \
       https://github.com/ziahamza/webui-aria2/archive/refs/heads/master.zip \
     && extract_zip "$tmp/w.zip" "$WEBROOT"; then
    echo "[webui] webui-aria2 -> $WEBROOT"; GOT_UI=1
  fi
fi
rm -rf "$tmp"
[ "$GOT_UI" -eq 1 ] || echo "[webui] 警告: aria2 前端下载失败 (lighttpd 仍会启动, 可稍后手动放入 $WEBROOT)"

# ---------- filebrowser ----------
# 首选免 API 直链 (asset 命名: linux-armv7-filebrowser.tar.gz), 失败再走 release API
FB_URL="https://github.com/filebrowser/filebrowser/releases/latest/download/linux-armv7-filebrowser.tar.gz"
tmp="$(mktemp -d)"
if ! curl -fsSL --max-time 60 -o "$tmp/fb.tgz" "$FB_URL"; then
  FB_URL="$(jget https://api.github.com/repos/filebrowser/filebrowser/releases/latest 'linux-armv7-filebrowser\.tar\.gz$')"
  if [ -z "$FB_URL" ] || ! curl -fsSL --max-time 60 -o "$tmp/fb.tgz" "$FB_URL"; then
    echo "[webui] 警告: filebrowser armv7 下载失败 (跳过)"
    rm -rf "$tmp"; exit 0
  fi
fi
tar -xzf "$tmp/fb.tgz" -C "$tmp" 2>/dev/null || true
FB="$(find "$tmp" -maxdepth 2 -type f -name filebrowser 2>/dev/null | head -n1)"
if [ -n "$FB" ]; then
  install -m 0755 "$FB" "$ROOTFS/usr/local/bin/filebrowser" \
    && echo "[webui] filebrowser → /usr/local/bin/filebrowser"
else
  echo "[webui] 警告: filebrowser 包内未找到二进制"
fi
rm -rf "$tmp"
exit 0
