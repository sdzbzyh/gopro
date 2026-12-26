#!/bin/sh
# Supertube 桌面 — 可移动存储 API
#   op=list                只读 JSON (免鉴权头): 可移动磁盘/分区数组, 含卷标/类型/大小/
#                          挂载点/用量; 系统盘 (/) 所在磁盘不列出; 无盘则 disks=[]
#   op=mount&dev=<分区>     写操作 (需 X-Desk): 挂载到 /media/<dev>, 回 "ok <挂载点>"
#   op=eject&dev=<整盘>     写操作 (需 X-Desk): 卸载该盘全部已挂分区 + sync +
#                          SCSI 设备删除 (device/delete), 回 "ok"
# 设备名只接受 sdX[N] / mmcblkN[pM] 形态, 且整盘不得为系统盘 — 防路径穿越/误拔系统盘。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

OP=""; DEV=""
old_IFS=$IFS; IFS='&'
for kv in $QUERY_STRING; do
  case "$kv" in
    op=*)  OP=${kv#op=} ;;
    dev=*) DEV=${kv#dev=} ;;
  esac
done
IFS=$old_IFS
DEV=$(printf '%s' "$DEV" | sed 's/+/ /g; s/%/\\x/g' | while IFS= read -r l || [ -n "$l" ]; do printf '%b' "$l"; done)

num() { case "$1" in ''|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }
jes() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\r\n'; }
# 系统盘设备名 (rootfs 所在整盘), 列表排除 + 写操作拒绝
resolve_basename() { # $1=路径 → 逐跳 readlink 的最终 basename (相对目标取基名再拼 /dev/)
  _p=$1; _n=0
  while [ -L "$_p" ] && [ $_n -lt 10 ]; do
    _t=$(readlink "$_p" 2>/dev/null) || break
    [ -n "$_t" ] || break
    case "$_t" in /*) _p=$_t ;; *) _p=${_t##*/} ;; esac
    case "$_p" in /*) : ;; *) _p=/dev/$_p ;; esac
    _n=$((_n+1))
  done
  printf '%s' "${_p##*/}"
}
find_rootdev() { # 输出 "<分区名> <整盘名>": mounts 根源逐跳解链接; 整盘不在 /sys/block 时再用
               # 根 fs 设备号经 /sys/dev/block 反查分区名兜底 (源为 by-label//dev/root 等形态时)
  _src=$(awk '$2=="/"{s=$1} END{print s}' /proc/mounts)
  [ -n "$_src" ] || _src=$(df / 2>/dev/null | awk 'NR==2{print $1}')
  _part=$(resolve_basename "$_src")
  _rd=$(printf '%s' "$_part" | sed 's/[0-9]*$//; s/p$//')
  if [ ! -e "/sys/block/$_rd" ]; then
    _mm=$(stat -c '%t %T' / 2>/dev/null); _maj=${_mm%% *}; _min=${_mm##* }
    case "$_maj" in ''|*[!0-9a-fA-F]*) : ;;
      *) case "$_min" in ''|*[!0-9a-fA-F]*) : ;;
           *) _tgt=$(readlink "/sys/dev/block/$((0x$_maj)):$((0x$_min))" 2>/dev/null)
              if [ -n "$_tgt" ]; then
                _part=${_tgt##*/}
                _rd=$(printf '%s' "$_part" | sed 's/[0-9]*$//; s/p$//')
              fi ;;
         esac ;;
    esac
  fi
  printf '%s %s' "$_part" "$_rd"
}
_rootline=$(find_rootdev)
ROOTPART=${_rootline%% *}
ROOTDEV=${_rootline##* }
ROOTSRCRAW=$(awk '$2=="/"{s=$1} END{print s}' /proc/mounts)   # 末条 / 挂载为准 (堆叠挂载时首条可能是 initramfs 空根 rootfs)
ROOTBACKED=""
case "$ROOTSRCRAW" in
  /dev/*) : ;;   # 根源即设备路径, 无需回溯
  *) # 根源非设备路径 (如 overlay 根的 rootfs): 沿根行 options 的 *dir= 挂载点回溯底层源设备
     _opts=$(awk '$2=="/"{o=$4} END{print o}' /proc/mounts)
     for _mp in $(printf '%s' "$_opts" | tr ',' '\n' | sed -n 's/^[a-z]*dir=//p' | tr ':' ' '); do
       _src2=$(awk -v mp="$_mp" '$2==mp{print $1; exit}' /proc/mounts)
       case "$_src2" in /dev/*) ROOTBACKED="$ROOTBACKED $_src2" ;; esac
     done
     [ -n "$ROOTBACKED" ] || {
       _src3=$(awk '$2=="/mnt/esquash"{print $1; exit}' /proc/mounts)
       case "$_src3" in /dev/*) ROOTBACKED=" $_src3" ;; esac
     }
     ;;
esac
if [ ! -e "/sys/block/$ROOTDEV" ] && [ -n "$ROOTBACKED" ]; then
  _b1=${ROOTBACKED# }
  ROOTDEV=$(printf '%s' "${_b1##*/}" | sed 's/[0-9]*$//; s/p$//')
fi
is_root_source() { # $1=dev → /dev/$1 为根挂载源、或根 overlay 回溯到的底层源设备时回 0
  [ "$ROOTSRCRAW" = "/dev/$1" ] && return 0
  case " $ROOTBACKED " in *" /dev/$1 "*) return 0 ;; esac
  return 1
}
is_root_disk() { # $1=整盘名 → 盘上含根文件系统时回 0: ROOTDEV 命中 / 分区名==ROOTPART /
                 # 任一分区在 /proc/mounts 中即为根 (/) 的挂载源 (后者不依赖推导结果)
  [ -n "$ROOTDEV" ] && [ "$1" = "$ROOTDEV" ] && return 0
  for _pp in "/sys/block/$1/${1}"p* "/sys/block/$1/${1}"[0-9]* "/sys/block/$1"; do
    [ -e "$_pp" ] || continue
    _pn=${_pp##*/}
    [ -n "$ROOTPART" ] && [ "$_pn" = "$ROOTPART" ] && return 0
    is_root_source "$_pn" && return 0
  done
  return 1
}
is_diskname() {
  case "$1" in
    sd*[!0-9]) return 0 ;;
    mmcblk[0-9]*)
      case "$1" in *p[0-9]*) return 1 ;; *) return 0 ;; esac ;;
  esac
  return 1
}
is_partname() {
  case "$1" in
    sd*[0-9]) return 0 ;;
    mmcblk[0-9]*p[0-9]*) return 0 ;;
  esac
  return 1
}
parent_of() {
  case "$1" in
    mmcblk*p*) printf '%s' "${1%p*}" ;;
    sd*)       printf '%s' "$1" | sed 's/[0-9]*$//' ;;
    *)         printf '%s' "$1" ;;
  esac
}
blkid_val() { # $1=/dev/X $2=LABEL|TYPE → 值 (无则空)
  v=$(blkid -o value -s "$2" "$1" 2>/dev/null | head -n1)
  [ -n "$v" ] && { printf '%s' "$v"; return; }
  blkid -o full "$1" 2>/dev/null | tr ' ' '\n' | sed -n "s/^$2=\"\([^\"]*\)\"$/\\1/p" | head -n1
}
mountpoint_of() { awk -v d="/dev/$1" '$1==d{print $2; exit}' /proc/mounts; }
usage_of() { # $1=挂载点 → "总量KB 已用KB" (stat -f 直问 fs, 绕开 df 挂载表坑)
  st=$(stat -f -c '%b %f %S' "$1" 2>/dev/null)
  [ -n "$st" ] || { echo "0 0"; return; }
  printf '%s\n' "$st" | awk '{printf "%d %d", $1*$3/1024, ($1-$2)*$3/1024}'
}
part_json() { # $1=整盘 $2=分区名 → 一段 JSON (无尾逗号)
  pn=$2
  if [ "$pn" = "$1" ]; then sizef=/sys/block/$1/size; else sizef=/sys/block/$1/$pn/size; fi
  sec=$(num "$(cat "$sizef" 2>/dev/null)"); size_kb=$((sec / 2))
  mp=$(mountpoint_of "$pn")
  label=$(blkid_val "/dev/$pn" LABEL)
  fst=$(blkid_val "/dev/$pn" TYPE)
  if [ -n "$mp" ]; then
    m=$mp; mounted=1
    mf=$(awk -v d="/dev/$pn" '$1==d{print $3; exit}' /proc/mounts)
    [ -n "$mf" ] && fst=$mf
    set -- $(usage_of "$mp")
    total_kb=$(num "$1"); used_kb=$(num "$2")
  else
    m=""; mounted=0; total_kb=0; used_kb=0
  fi
  pct=0; [ "$total_kb" -gt 0 ] && pct=$((used_kb * 100 / total_kb))
  printf '{"dev":"%s","label":"%s","fstype":"%s","size_kb":%s,"mounted":%s,"mount":"%s","total_kb":%s,"used_kb":%s,"use_pct":%s}' \
    "$(jes "$pn")" "$(jes "$label")" "$(jes "$fst")" "$size_kb" "$mounted" \
    "$(jes "$m")" "$total_kb" "$used_kb" "$pct"
}
do_list() {
  printf 'Content-Type: application/json\r\n\r\n'
  out='{"disks":['; first=1
  for dp in /sys/block/sd* /sys/block/mmcblk*; do
    [ -e "$dp" ] || continue
    d=${dp##*/}
    is_diskname "$d" || continue
    is_root_disk "$d" && continue
    model=$( { cat "/sys/block/$d/device/vendor" 2>/dev/null; cat "/sys/block/$d/device/model" 2>/dev/null; } \
             | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//')
    [ -n "$model" ] || model=$d
    parts=""; pfirst=1
    for pp in "/sys/block/$d/${d}"p* "/sys/block/$d/${d}"[0-9]*; do
      [ -e "$pp" ] || continue
      pn=${pp##*/}
      is_partname "$pn" || continue
      pj=$(part_json "$d" "$pn")
      if [ $pfirst = 1 ]; then parts=$pj; pfirst=0; else parts="$parts,$pj"; fi
    done
    [ -n "$parts" ] || parts=$(part_json "$d" "$d")
    if [ $first = 1 ]; then first=0; else out="$out,"; fi
    rem=$(num "$(cat /sys/block/$d/removable 2>/dev/null)")
    out="$out{\"dev\":\"$(jes "$d")\",\"model\":\"$(jes "$model")\",\"removable\":$rem,\"parts\":[$parts]}"
  done
  printf '%s]}\n' "$out"
}
need_desk() { # 写操作鉴权: CGI Status 头须在空行前发 → 真 HTTP 403
  [ "${HTTP_X_DESK:-}" = "1" ] && return 0
  printf 'Content-Type: text/plain\r\nStatus: 403 Forbidden\r\n\r\n403 forbidden (missing X-Desk)\n'
  exit 0
}
do_mount() {
  need_desk
  printf 'Content-Type: text/plain\r\n\r\n'
  if ! is_partname "$DEV" && ! is_diskname "$DEV"; then
    printf 'fail: 非法设备名\n'; exit 0
  fi
  pd=$(parent_of "$DEV")
  if is_root_disk "$pd"; then
    printf 'fail: 系统盘拒绝挂载操作\n'; exit 0
  fi
  [ -b "/dev/$DEV" ] || { printf 'fail: 设备不存在\n'; exit 0; }
  mp=$(mountpoint_of "$DEV")
  [ -n "$mp" ] && { printf 'ok %s\n' "$mp"; exit 0; }
  mnt=/media/$DEV
  mkdir -p "$mnt" 2>/dev/null
  fst=$(blkid_val "/dev/$DEV" TYPE)
  ok=0
  # NTFS 优先 ntfs-3g (可写) 而不是内核只读驱动; exFAT 同理优先 FUSE 实现
  if [ "$fst" = ntfs ] && command -v ntfs-3g >/dev/null 2>&1; then
    ntfs-3g "/dev/$DEV" "$mnt" >/dev/null 2>&1 && ok=1
  fi
  [ $ok = 0 ] && { mount "/dev/$DEV" "$mnt" >/dev/null 2>&1 && ok=1; }
  if [ $ok = 0 ] && [ "$fst" = exfat ] && command -v mount.exfat >/dev/null 2>&1; then
    mount.exfat "/dev/$DEV" "$mnt" >/dev/null 2>&1 && ok=1
  fi
  [ $ok = 0 ] && [ -n "$fst" ] && { mount -t "$fst" "/dev/$DEV" "$mnt" >/dev/null 2>&1 && ok=1; }
  [ $ok = 0 ] && { mount -t vfat "/dev/$DEV" "$mnt" >/dev/null 2>&1 && ok=1; }
  if [ $ok = 1 ]; then
    printf 'ok %s\n' "$mnt"
  else
    err=$(mount "/dev/$DEV" "$mnt" 2>&1 | head -n1)
    printf 'fail: 挂载失败 (%s) %s\n' "${fst:-未知格式}" "$(printf '%s' "$err" | cut -c1-120)"
  fi
}
do_eject() {
  need_desk
  printf 'Content-Type: text/plain\r\n\r\n'
  is_diskname "$DEV" || { printf 'fail: 非法整盘名 (需 sdX/mmcblkN)\n'; exit 0; }
  if is_root_disk "$DEV"; then
    printf 'fail: 系统盘拒绝弹出\n'; exit 0
  fi
  [ -e "/sys/block/$DEV" ] || { printf 'fail: 设备不存在\n'; exit 0; }
  # 卸载该盘全部已挂载分区 (挂载源以 /dev/<整盘> 开头, 但排除整盘同名误伤其它盘: 按分区名前缀)
  fail=""
  for mline in $(awk -v p="/dev/$DEV" '$1 ~ ("^" p "([0-9]+|p[0-9]+)?$") {print $2}' /proc/mounts); do
    umount "$mline" 2>/dev/null || umount "/dev/$DEV" 2>/dev/null || fail="$fail $mline"
  done
  if [ -n "$fail" ]; then
    printf 'fail: 以下挂载卸载失败 (可能正被使用):%s\n' "$fail"; exit 0
  fi
  sync
  [ -e "/sys/block/$DEV/device/delete" ] && echo 1 > "/sys/block/$DEV/device/delete" 2>/dev/null
  printf 'ok 已安全弹出 %s\n' "$DEV"
}
case "$OP" in
  list)  do_list ;;
  mount) do_mount ;;
  eject) do_eject ;;
  *) printf 'Content-Type: text/plain\r\n\r\nfail: op=list|mount|eject\n' ;;
esac
exit 0
