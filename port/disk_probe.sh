#!/bin/sh
# disk_probe.sh — 在用户的 Debian PC 上对 GoPro 盘做只读取证, 输出一份文本报告
#
# 用法 (盘接到 Debian 后):
#   sudo sh port/disk_probe.sh /dev/sdX > disk_probe.txt
# 然后把 disk_probe.txt 提交推送到仓库, 分析端 (我) 拉取解读。
#
# 只读设计: 不写盘; 挂载用 ro,noload (不回放 journal)。
set -u
DEV="${1:?用法: sudo sh disk_probe.sh /dev/sdX > disk_probe.txt}"
[ -b "$DEV" ] || { echo "找不到块设备 $DEV"; exit 1; }

echo "########## disk_probe $(date -u '+%F %T UTC') dev=$DEV ##########"
echo
echo "===== 1. 盘与分区 ====="
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT "$DEV" 2>/dev/null
echo "--- fdisk -l ---"
fdisk -l "$DEV" 2>/dev/null
echo "--- blkid ---"
blkid 2>/dev/null | grep -F "$DEV"

echo
echo "===== 2. image0 @2MiB (LBA4096) 与 image1 @164MiB (LBA335872) ====="
for LB in 4096 335872; do
  echo "--- @LBA $LB 头2块 (name22+size4+uImage魔数) ---"
  dd if="$DEV" bs=512 skip="$LB" count=2 2>/dev/null | od -A d -t x1z -v | head -8
done
echo "--- python3 解析+md5 校验 (三段链) ---"
python3 - "$DEV" 2>/dev/null <<'PYEOF' || echo "(python3 不可用或解析失败, 见上方 hexdump)"
import struct, hashlib, sys
for base_lba in (4096, 335872):
    base = base_lba * 512
    print(f"@LBA {base_lba}:")
    try:
        with open(sys.argv[1], 'rb') as f:
            off, n = 0, 0
            while n < 4:
                f.seek(base + off)
                head = f.read(26)
                if len(head) < 26: break
                name = head[:22].rstrip(b'\0')
                size = struct.unpack('>I', head[22:26])[0]
                if not name or not all(32 <= c < 127 for c in name) or size == 0 or size > 167772160:
                    print(f"  +{off}: 链结束或非法 (name={name[:22]!r})"); break
                f.seek(base + off + 26); data = f.read(size); tail = f.read(34)
                if len(tail) < 34:
                    print(f"  +{off}: {name.decode()} size={size} 尾部不完整"); break
                flag = struct.unpack('>H', tail[:2])[0]
                md5hex = tail[2:].decode(errors='replace')
                calc = hashlib.md5(head + data).hexdigest()
                status = "OK" if (flag == 0x20 and calc == md5hex) else f"FAIL(flag=0x{flag:04x} tail={md5hex} calc={calc})"
                extra = ""
                if n == 0 and data[:4] == b'\x27\x05\x19\x56':
                    isize = struct.unpack('>I', data[12:16])[0]
                    iname = data[32:64].split(b'\0')[0].decode(errors='replace')
                    extra = f" [uImage size={isize} name={iname!r}]"
                print(f"  +{off}: {name.decode()} size={size} md5={status}{extra}")
                off += 26 + size + 34; n += 1
    except Exception as e:
        print(f"  读取失败: {e}")
PYEOF

echo
echo "===== 3. sda1 文件系统内容 (只读挂载) ====="
PART="${DEV}1"
if [ -b "$PART" ]; then
  MP="$(mktemp -d)"
  if mount -o ro,noload "$PART" "$MP" 2>/dev/null; then
    echo "--- 根目录 (出厂布局特征 vs 我们的 rootfs) ---"
    ls -la "$MP" | head -40
    echo "--- 关键文件 ---"
    for f in supertube_rootfs.squash sbin/init etc/os-release boot/uImage_arm_gz etc/passwd; do
      if [ -e "$MP/$f" ]; then
        echo "  有: $f ($(ls -la "$MP/$f" | awk '{print $5}') 字节) $(head -c 100 "$MP/$f" 2>/dev/null | tr -d '\0' | head -1)"
      else
        echo "  无: $f"
      fi
    done
    echo "--- 占用 ---"; du -sh "$MP" 2>/dev/null | tail -1
    umount "$MP"
  else
    echo "挂载失败 (可能文件系统损坏)"
  fi
  rmdir "$MP"
else
  echo "无分区 $PART"
fi

echo
echo "===== 4. SATA/磁盘健康 (ATA 写错误是上一轮日志的焦点) ====="
dmesg 2>/dev/null | grep -E "ata[0-9]" | tail -30
echo "--- ATA 错误计数 ---"
dmesg 2>/dev/null | grep -c "ata.*exception" || true
echo "--- smartctl (若安装: apt install smartmontools) ---"
if command -v smartctl >/dev/null 2>&1; then
  smartctl -H -A "$DEV" 2>/dev/null | head -40
else
  echo "(未安装 smartmontools)"
fi

echo
echo "########## 完成 ##########"
