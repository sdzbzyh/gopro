# GoPro Supertube (d411 / XCode 6) 现代 OS 移植套件

> 目标: 在保留原厂内核与恢复能力的前提下, 让设备运行现代用户态 (Alpine/Debian)。
> 逆向依据见 `../analysis/README.md`; 本目录脚本在 **您的 PC (x86_64 Linux, 有外网)** 与 **设备串口 shell** 上执行。

---

## 0. 移植所依据的硬件/内核事实 (均已从固件验证)

| 项目 | 值 | 来源 |
|---|---|---|
| CPU | 双核 Cortex-A9 (ARMv7-A, VFPv3/NEON), THUMB2 内核, SMP, L2 PL310 1MiB | boot log + `*_config` |
| 内核 | Linux **3.10.12** (arm-eabi- 工具链), `CONFIG_MACH_XCODE6_SDK=y`, **ATAGS 启动 (无 DTB)**, machid 由 U-Boot 传入 | IKCONFIG 提取 |
| 内存 | 1 GiB DDR3L: **D9PXV = Micron MT41K256M16HA-125:E (4Gb, 256M×16, DDR3L-1600, 96-ball FBGA)** ×2; 板上另有 **2 处空焊盘** | 用户提供丝印 + 查证 |
| 分区 | `VMSPLIT_2G` + `HIGHMEM`, 无 LPAE → 物理寻址上限 4 GiB (32-bit) | config |
| 内核能力 | ✅ EXT2/4, SQUASHFS, TMPFS, FUSE, NFS/CIFS, BRIDGE/VLAN/TUN, DEVTMPFS, INET/IPv6, NAMESPACES(UTS/IPC/PID/NET), KEYS, MAGIC_SYSRQ, IKCONFIG_PROC(``/proc/config.gz``), KALLSYMS_ALL(恢复内核), 未签名模块 | config |
| 内核缺失 | ❌ **CGROUPS / USER_NS / SECCOMP / FHANDLE / AUDIT** → **不可用 systemd**, 选 OpenRC (Alpine) 或 sysvinit (Debian) | config |
| SATA | `CONFIG_SATA_VIXS_AHCI=y` (Synopsys AHCI 变体), U-Boot `scsi` 可用 | config + U-Boot |
| 以太网 | 双口 **Synopsys DesignWare GMAC** ("SynopGMAC" v1.0, RGMII, Marvell PHY 0x01410e20) | com15.log |
| SD 卡 | `CONFIG_MMC_XCODE_SDH=y` | config |
| USB | XHCI + EHCI + OHCI + `USB_SDUH_HCD`(Vixs), USB_STORAGE, FTDI 串口 | config |
| WiFi | **Atheros AR6004 (USB) + ath6kl** — 模块 `compat.ko/cfg80211.ko/ath6kl_usb.ko` (out-of-tree, vermagic 3.10.12) + 固件 `ath6k/AR6004/hw3.0/*` | 出厂 rootfs (已入 `assets/`) |
| 蓝牙 | Atheros AR3k (固件 `ar3k/1020201/*`, MAC 来自 Sparam 0x10) | 出厂 rootfs |
| 串口 | `ttyS0 115200` (inittab getty) | 出厂 rootfs |
| 持久存储 | 任意 SATA 盘 / USB 盘 (无 SATA 时 USB 盘枚举为 `sda`) | 启动链 |

---

## 1. 总体思路 (路线 A: 不动内核)

```
PC: build_rootfs_*.sh  →  rootfs-*.tar.gz
PC: prepare_disk.sh /dev/sdX  →  成品盘 (GPT + 352MiB 固件保留区 + ext4 rootfs + /boot/uImage_arm_gz)
设备: 插盘上电 → U-Boot `boots`(ext2load /boot/uImage_arm_gz) → 3.10.12 内核
      → 内嵌 initramfs (Morega init: 挂 /dev/sda1, switch_root) → 新系统 /sbin/init
```

- **NOR/恢复区完全不动**: 硬盘坏了/系统崩了, 拔盘即回到自动恢复 (SD/USB/网络下载 recovery.bin), 串口永远可救。
- 内核复用出厂能力 (SATA/USB/网卡/WiFi 全驱动已内置), 现代化全部发生在用户态。

### 三条可用的内核来源 (任选)
| 路径 | 说明 |
|---|---|
| **A1. 盘上 `/boot/uImage_arm_gz`** (推荐) | U-Boot env `boots=scsi scan;ext2load scsi 0 10000000 /boot/uImage_arm_gz;bootm`; 我们已把该内核放入 rootfs (`assets/boot/`, orsonzou 构建, 含同一 initramfs) |
| **A2. NOR 内核 (已刷)** | env `bootf`: `sf read $loadaddr 0x180000 0x650000; bootm` — 盘上无需内核, 但需 env 指向 bootf |
| **A3. HDD 固件槽 (FW1/FW2)** | U-Boot `boot_hdd1`: `scsi read 20000000 1000 5000; cp.b 2000001a 10000000 a00000; bootm` — 跳过 26B 头 (name22+size4) 后 bootm, 即 load.sh 同款镜像 |

---

## 2. 操作步骤

### 2.1 获取 rootfs (二选一)

**方式一 (推荐): 直接下载 CI 成品** — 本仓库 GitHub Actions (`build-rootfs.yml`) 每次提交/每周自动在
Ubuntu runner 上构建两套 rootfs 并发布到 **Release `rootfs-latest`**:
`rootfs-alpine-armv7.tar.gz` / `rootfs-debian-armhf.tar.gz` (+ SHA256SUMS)。下载后直接进入 2.2。

**方式二: 本地构建** (x86_64 Linux, 需外网):
```bash
sudo apt install qemu-user-static binfmt-support curl python3 unzip debootstrap   # Ubuntu <= 25.10
# Ubuntu 26.04+: sudo apt install qemu-user qemu-user-binfmt curl python3 unzip debootstrap
cd port
./build_rootfs_alpine.sh          # 推荐: Alpine armv7 + OpenRC, 自动探测 latest-stable (默认 root/gopro)
# 或
./build_rootfs_debian.sh          # Debian trixie armhf + sysvinit (可传参 bookworm)
```
> Debian 脚本**不装 systemd**: 目标内核无 CGROUPS/USER_NS/SECCOMP, sysvinit-core 是硬性要求。

### 2.2 刷盘 (PC)
```bash
sudo ./prepare_disk.sh /dev/sdX rootfs-alpine-armv7.tar.gz
# sdX = SATA SSD/U盘 (会二次确认防误抹)
```

### 2.3 上电
- 插盘 → 上电 → 串口 (GND TX RX VCC, 底部近螺丝→顶部, 115200) 应看到: U-Boot → `loading kernel from HDD` → Linux → switch_root → getty。
- 登录 `root / gopro`, 然后: `passwd` 改密码, `ip addr` / SSH (端口 22)。

### 2.4 备选: 不拔盘, 设备内安装 (盘已分好区但没装系统)
见 `install_to_sda1.sh` 头注释 (TFTP/nc 把 tarball 送进恢复 shell 再解包)。

### 2.5 WiFi (AR6004)
```sh
insmod /lib/modules/3.10.12/AR6004/compat.ko
insmod /lib/modules/3.10.12/AR6004/cfg80211.ko
insmod /lib/modules/3.10.12/AR6004/ath6kl_usb.ko debug_quirks=0x800220
# 固件已在 /lib/firmware/ath6k/AR6004/; GPIO 供电复位序列见出厂 home/wifi/load_wifi_drv.sh
wpa_supplicant -B -Dnl80211 -iwlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf
udhcpc -i wlan0
```
(出厂脚本 `assets/` 同级的 `../analysis/extracted/sqfs_rootfs_ramdisk/home/wifi/` 有完整 GPIO 上电时序, 如遇不枚举照抄 `test_gpio 46/49` 序列。)

### 2.6 出厂即装的负载软件与 Web 界面

两套 rootfs 均默认安装 (构建期注入, 开箱即用):

| 端口 | 服务 | 说明 |
|---|---|---|
| 22/tcp | OpenSSH | `ssh root@<ip>` (root/gopro, 首次登录改密) |
| 80/tcp | lighttpd + **aria2 Web 前端** | AriaNg (失败自动回退 webui-aria2), 管理下载任务 |
| 8080/tcp | **filebrowser** | 文件管理器, 浏览/上传整个文件系统, 默认 `admin/admin` (务必修改) |
| 6800/tcp | aria2 RPC | 按需启动, 见下方命令 |
| 1900/udp | minidlna (DLNA/UPnP) | 媒体库默认扫描 `/var/lib/minidlna`, 媒体目录改 `/etc/minidlna.conf` 的 `media_dir=` |
| — | Samba | 默认 `[homes]` 共享, 加共享改 `/etc/samba/smb.conf` |
| — | ffmpeg | 软件转码/推流 (双 A9 软解能力有限; ViXS 硬件转码引擎为专有栈, 新系统不可用) |

常用命令:
```sh
# 启动 aria2 RPC 供 Web 界面控制 (下载目录示例 /mnt/data 下载)
mkdir -p /mnt/data/downloads
aria2c --enable-rpc --rpc-listen-all --rpc-allow-origin-all --rpc-secret=changeme \
       --dir=/mnt/data/downloads --max-concurrent-downloads=4

# WiFi 开机后若未自动连, 手动 (配置见 /etc/wpa_supplicant/wpa_supplicant.conf)
wpa_supplicant -B -Dnl80211 -iwlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf && udhcpc -i wlan0   # Alpine
wpa_supplicant -B -Dnl80211 -iwlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf && dhclient wlan0     # Debian
```

---

## 3. 自定义内核 (可选, 路线 A+)

现有两个 .config 已提取: `../analysis/extracted/kernelramfs_config` (启动内核) 与 `flashkernel_config`。
- 工具链: `CROSS_COMPILE=arm-eabi-` (Android NDK r10e era), 可用 `arm-linux-gnueabihf-` 替代;
- 内核源: 需 ViXS/Morega vendor tree (未公开) — 若拿不到, **不重编内核**也能完成移植;
- 若仅需包装 (如自制 initramfs/DTB), 用 `mk_uimage.py` 生成厂商格式 uImage (hcrc@4 变体, 已对原厂镜像自校验):
```bash
python3 mk_uimage.py build payload.bin out.uimage --load 0x60000000 --type kernel --comp lzma --name "mykernel"
python3 mk_uimage.py verify out.uimage
```

---

## 4. RAM 升级 (结合丝印 D9PXV 结论)

| 方案 | 内容 | 预期 | 备注 |
|---|---|---|---|
| 现状 | 2× MT41K256M16HA-125:E (D9PXV, 4Gb) | **1 GiB** | U-Boot 打印 `Memory Channel 0 presents` |
| 方案1 | **补焊 2 处空焊盘** (同款 D9PXV) | **2 GiB** (若为通道1) | U-Boot 已有双通道探测 (`Memory Channel 1 presents`), 上电看 DRAM init 即知 |
| 方案2 | 4 颗全换 8Gb x16 (MT41K512M16, 需确认同 96-ball 封装) | **4 GiB** | 32-bit 物理寻址上限, 内核 HIGHMEM 已开; 风险最高 |
| 软件侧 | 现 cmdline `mem=255M`、uenv `memsize=0x20000000` 均远小于物理内存 | 已有 1G 也先改 | 移植盘的 bootargs 不写 `mem=` 即用满 |

---

## 5. 路线 B: 主线内核 (长期评估)

| 子系统 | 主线驱动 | 可行性 |
|---|---|---|
| SATA | `ahci_platform` (Vixs AHCI 为 Synopsys 变体) | 中-高, 需寄存器差异验证 |
| 以太网 | **stmmac** (DesignWare GMAC) + Marvell PHY | 高 (同源 IP) |
| USB | xhci-plat / ehci-platform / ohci-platform (SDUH=DW USB3?) | 中 |
| SD | dwmmc/sdhci-pl01x 视控制器而定 | 需辨认 IP |
| WiFi | ath6kl **主线已支持** (USB) | 高 |
| 时钟/复位/管脚 | 无公开 SoC 文档 | **最大障碍**, 需逆向 U-Boot `Memory Init`/`XCode` 驱动 |
| 设备树 | 内核走 ATAGS, 主线需 DTB | 需从零写 DTS |

结论: 路线 B 工作量以月计, 建议先完成路线 A 使用, 同时把 U-Boot 内存初始化与 `xcode-*` 驱动逆向作为 DTS 素材 (U-Boot 2013.01 源可对照 vendor patch)。

---

## 6. 救砖与回退 (任何时候可用)

1. **恢复出厂**: 串口进 U-Boot → 按 `../analysis/docs/刷机教程_命令行.txt` TFTP 刷 uboot/uenv/kernelramfs;
2. **自动恢复**: 拔盘上电 → NOR initramfs → SD/USB 放 `recovery.bin` 或网络下载 (服务器仍在线);
3. **A/B 互备**: U-Boot 槽 A/B (0x80000/0x100000) 与 HDD FW1/FW2 双槽, 单槽写坏可回退;
4. 本仓库 `../analysis/` 内保留全部原厂镜像与解析脚本, 可随时重建任何部件。

---

## 7. 文件清单

| 文件 | 说明 |
|---|---|
| `build_rootfs_alpine.sh` | 构建 Alpine armv7 rootfs (推荐, 自动探测 latest-stable) |
| `build_rootfs_debian.sh` | 构建 Debian trixie armhf + sysvinit rootfs |
| `fetch_webui.sh` | 下载 aria2 前端 + filebrowser 到 rootfs (构建脚本自动调用) |
| `../.github/workflows/build-rootfs.yml` | Actions: 矩阵构建两套 rootfs → Release `rootfs-latest` |
| `prepare_disk.sh` | PC 端刷盘 (GPT + 352MiB 保留区 + ext4 + rootfs) |
| `install_to_sda1.sh` | 设备端备选安装 (恢复 shell 内解包) |
| `mk_uimage.py` | 厂商 uImage 打包/校验 (hcrc@4 变体) |
| `assets/lib/modules/3.10.12/AR6004/` | 出厂 WiFi 模块 (vermagic 3.10.12) |
| `assets/lib/firmware/{ath6k,ar3k}/` | WiFi/BT 固件 |
| `assets/boot/uImage_arm_gz` | 引导内核 (orsonzou_recovery 构建, 含 initramfs) |
