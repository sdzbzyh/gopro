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
| boot_hdd 内建 bootargs | `earlyprintk loglevel=8 console=ttyS0,115200 initcall_debug=0 ethaddr=… rootfstype=yaffs2 mem=255M button=0 bootver=…` — **可用内存仅 255 MiB**, 无 `root=` (load.sh 默认 /dev/sda1) | com13.log 实机 |

---

## 1. 总体思路 (路线 A: 不动内核)

**实际启动链 (由 com13.log 实机日志 + 出厂 load.sh/recovery.bin 逐字节逆向确认):**

```
U-Boot bootcmd = boot_hdd clear
  → 扫 image0 @LBA 4096 (2MiB): 三段链 [kernel_initrd][rootfs][moregafw_tar]
      每段 = [name22][size4BE][data][尾34B = u16BE 0x0020 + md5hex32]
      ★ md5 = md5(26字节段头 + data)  ← U-Boot 与 load.sh 统一规则, 由 recovery.bin 实测确认
  → 校验整条链 (三段 name/size/md5 全过) → 跳过 26B 段头 cp.b → bootm → 出厂 3.10.12 内核
  → 失败则扫 image1 @LBA 335872 (164MiB); 两槽皆败 → 进 NOR 恢复循环
      (恢复会联网下载 recovery.bin 重写 image 槽, 且 prepare_sda 可能因 e2fsck I/O 失败
       触发 mkfs 清盘 — 所以失败后必须用 prepare_disk.sh 整盘重刷)
  → initramfs init → load.sh load():
      1) 按名 kernel_initrd 找到槽 → 取其 rootfs 段 → 校验 md5 → 解出到 tmpfs
      2) mount /dev/sda1 → 与盘上 /supertube_rootfs.squash 比对, 不同则用镜像的覆盖
      3) mount -t squashfs 盘上 squash → /newroot → switch_root 进引导层
  → 引导层 (busybox + pivot 脚本) pivot_root 到 sda1 ext4 → 真实系统 /sbin/init
  注: boot_hdd 内建 bootargs 含 mem=255M (无 root=, load.sh 用默认 /dev/sda1)
```

```
PC: build_rootfs_*.sh  →  rootfs-*.tar.gz (内含 supertube_rootfs.squash 引导层 + /boot/uImage_arm_gz)
PC: prepare_disk.sh /dev/sdX → 成品盘:
      GPT | 保留区[0..352MiB): image0@2MiB + image1@164MiB | sda1 ext4@352MiB: rootfs + squash
设备: 插盘上电 → 上述启动链 → 新系统 (root/gopro)
```

- **NOR/恢复区完全不动**: 硬盘坏了/系统崩了, 拔盘即回到自动恢复 (SD/USB/网络下载 recovery.bin), 串口永远可救。
- 内核复用出厂能力 (SATA/USB/网卡/WiFi 全驱动已内置), 现代化全部发生在用户态。
- 引导层存在的原因: 出厂 init 只认 `supertube_rootfs.squash` 文件, 且内核**无 overlayfs**
  → squashfs 只读, 必须借它 pivot 到可写 ext4 (脚本 `assets/bootstrap/init`)。

### 三条可用的内核来源 (任选)
| 路径 | 说明 |
|---|---|
| **A1. image0 分段 @2MiB** (推荐, `prepare_disk.sh` 自动写) | U-Boot 默认 `bootcmd=boot_hdd clear`: 扫 2MiB 处 `kernel_initrd` 分段 → bootm; 分段格式与 recovery.bin 完全一致 (name22+size4+uImage+md5尾) |
| **A2. image1 分段 @164MiB** (备槽) | `boot_hdd` 第一槽失败后的回退; `prepare_disk.sh` 写入相同分段, 双槽互备 |
| **A3. 盘上 `/boot/uImage_arm_gz`** (手动回退) | env `boots=scsi scan;ext2load scsi 0 10000000 /boot/uImage_arm_gz;bootm` — **仅手动**; 注意 U-Boot ext2load 对 ext4 (extents/64bit) 兼容性差, `boot_hdd` 不依赖文件系统 |
| **A4. NOR 内核 (已刷)** | env `bootf`: `sf read $loadaddr 0x180000 0x650000; bootm` — 盘上无需内核, 但需 env 指向 bootf |

---

## 2. 操作步骤

### 2.1 获取 rootfs (二选一)

**方式一 (推荐): 直接下载 CI 成品** — 本仓库 GitHub Actions (`build-rootfs.yml`) 每次提交/每周自动在
Ubuntu runner 上构建两套 rootfs 并发布到 **Release `rootfs-latest`**:
`rootfs-alpine-armv7.tar.gz` / `rootfs-debian-armhf.tar.gz` (+ SHA256SUMS)。下载后直接进入 2.2。

**方式二: 本地构建** (x86_64 Linux, 需外网):
```bash
sudo apt install qemu-user-static binfmt-support curl python3 unzip debootstrap squashfs-tools   # Ubuntu <= 25.10
# Ubuntu 26.04+: sudo apt install qemu-user qemu-user-binfmt curl python3 unzip debootstrap squashfs-tools
cd port
./build_rootfs_alpine.sh          # 推荐: Alpine armv7 + OpenRC, 自动探测 latest-stable (默认 root/gopro)
# 或
./build_rootfs_debian.sh          # Debian trixie armhf + sysvinit (可传参 bookworm)
```
> Debian 脚本**不装 systemd**: 目标内核无 CGROUPS/USER_NS/SECCOMP, sysvinit-core 是硬性要求。
> 构建脚本会自动生成 `supertube_rootfs.squash` 引导层并打进 tarball (需 `mksquashfs` + `python3`)。

### 2.2 刷盘 (PC)
```bash
sudo ./prepare_disk.sh /dev/sdX rootfs-alpine-armv7.tar.gz
# sdX = SATA SSD/U盘 (会二次确认防误抹)
# 做三件事: GPT+ext4 分区、解包 rootfs、写入 image0/image1 引导分段并回读校验
```

### 2.3 上电与预期串口日志
插盘 → 上电 → 串口 (GND TX RX VCC, 底部近螺丝→顶部, 115200) 预期:
```
U-Boot ... boot_hdd ...
<3.10.12 内核启动, SATA 枚举 Hitachi ...>
[    x.x] squashfs: ...
[bootstrap] 引导层启动 ...          ← squashfs 引导层被 switch_root 进入
[bootstrap] pivot_root 完成, 启动真实系统 /sbin/init
OpenRC (Alpine) / sysvinit (Debian) 启动日志 ...
d411 login:        (或 getty on ttyS0)
```
登录 `root / gopro`, 然后: `passwd` 改密码, `ip addr` / SSH (端口 22)。

**排障表:**

| 现象 | 原因 | 处理 |
|---|---|---|
| U-Boot 反复 `image header invalid` ×2 后进恢复 | 分段 md5/链格式错 (md5 必须覆盖段头), 或分段没写入 | 重跑新版 `prepare_disk.sh` (看 `[5/5] 回读校验` 是否三段全 OK) |
| `EXT4-fs: Couldn't mount because of unsupported optional features (2000)` | 新版 mkefs 开了 `metadata_csum_seed`, 内核 3.10 不认识 | 新版 `prepare_disk.sh` 已关该特性重刷; 若手工 mkfs 用 `-O ^metadata_csum_seed,^metadata_csum,^64bit` |
| 恢复流程跑起来 (自动下载/写盘/风扇响) | image 两槽都被判无效 → NOR 恢复 | 等它跑完或直接断电 (不写 NOR, 不会砖); 然后整盘重刷 |
| load.sh 打印 `can't find rootfs` 后 reboot 循环 | 镜像缺 rootfs/moregafw 段 (load() 要求三段齐全) | 用新版 `prepare_disk.sh` 重刷 (已自动拼三段链) |
| `Failed to switch_root` 后 reboot 循环 | sda1 上没有 `supertube_rootfs.squash` 且镜像 rootfs 段缺失 | 同上, 重刷 |
| 卡在 `[bootstrap] FATAL ... 调试 shell` | sda1 没有 `/sbin/init` 或分区没挂上 | shell 里 `mount /dev/sda1 /mnt/newroot` 看内容; 重跑刷盘 |
| 内核起来但网口/WiFi 不工作 | 驱动模块未加载 | WiFi 见 §2.5; 网口应内置 (boot log 有 SynopGMAC) |
| 串口大量 `ata1.00: WRITE FPDMA QUEUED ... ATA bus error` | 盘/线/控制器写链路不稳 (曾导致恢复写 image0 失败、e2fsck 失败触发 mkfs) | 换线/重插、 Debian 上 `smartctl -A` 看盘健康; 见 `disk_probe.sh` |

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
| 80/tcp | **Supertube Web 桌面** (自研, 中文) + lighttpd | 图标桌面聚合各服务; AriaNg 在 `/aria/`, CGI API 在 `/api/*.sh` (状态/关机/重启/在线升级) |
| 8080/tcp | **filebrowser** | 文件管理器, 浏览/上传整个文件系统; 首次建库密码 `gopro-admin-2026` (≥12位; 若库由旧版随机密码生成, `grep -i password /var/log/filebrowser.log` 查看, 或停服务后 `filebrowser --database /var/lib/filebrowser.db users update admin --password <新密码>`) |
| 6800/tcp | aria2 RPC | 按需启动, 见下方命令 |
| 1900/udp | minidlna (DLNA/UPnP) | 媒体库默认扫描 `/var/lib/minidlna`, 媒体目录改 `/etc/minidlna.conf` 的 `media_dir=` |
| 445/tcp | Samba | 登录 `root/gopro`, 共享 `[home]` = 整个文件系统; 加共享改 `/etc/samba/smb.conf` (账号构建期预建, 见 build_rootfs_*.sh) |
| — | ffmpeg | 软件转码/推流 (双 A9 软解能力有限; ViXS 硬件转码引擎为专有栈, 新系统不可用) |

> 内存: boot_hdd 内建 bootargs 只有 `mem=255M` (与出厂相同, 出厂系统也自建 512MB swapfile)。
> 两套 rootfs 首启会**后台**创建 `/swapfile` (512MB) 并 swapon——首启约 1 分钟内 `free` 可见 swap。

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

### 2.7 Web 桌面与在线升级

- **桌面入口**: `http://<ip>/` — 中文图标桌面 (文件管理/下载中心/媒体服务/网络共享/系统管理/关于),
  窗口化打开 filebrowser(:8080) 与 AriaNg(/aria/), 右侧内存/运行时间/存储实时小组件。
- **关机/重启**: 桌面「系统管理」按钮, 或 SSH/串口 `poweroff` / `reboot`。
  若硬件不支持断电, 停稳在最后一条日志后可直接拔电 (等效安全关机)。
- **在线升级 (覆盖式 v1)**: 桌面「系统管理 → 在线升级」→ 下载 Release `rootfs-latest` 最新包 →
  sha256 校验 → 备份 /etc,/root → 解包覆盖 `/` → 自动重启。**升级期间勿断电** (约 2–5 分钟)。
  内核 (uImage, 裸扇区) 不在覆盖范围: 内核变更仍需重刷。
- **控制台降噪 (实测闭环)**: ① ViXS watchdog 心跳 (`Watchdog:flag=… count=…`, KERN_ERR 级)
  ② SynopGMAC 每 120s 周期 `Link UP eth0` 打印 (≤2 级, 非真闪断——全程无 down) ③ 硬盘 APM
  磁头停靠咔嗒 (APM 128 → hdparm `-B 254` 除根)。守护 `/etc/local.d/printk.start`
  (纯参数展开读值——busybox read 对该 /proc 文件取不到值) 恒压 console_loglevel=**2**:
  串口静默, `dmesg` 环形缓冲完整保留, emergency/alert 仍上屏。
- **安全模型**: 局域网信任 (root CGI, `X-Desk` 请求头防 CSRF 误触) — **勿将 80 端口暴露公网**;
  filebrowser 首次建库密码 `gopro-admin-2026` (≥12 位, 构建期已预置)。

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
| 软件侧 | cmdline `mem=255M` 圈 255MiB 给系统 (内核实测 `Memory: 255MB total`); 余 768MiB 由 xcdrv 的 fb 池占用 (模块参数 `allocator_himem_size` 默认 -1 自动→日志 `total_fb_size=0x30000000`, 转码帧数据走此池) | **不可直接去 `mem=`**: fb 池在高端裸物理段、内核未登记其 reserve, 去掉 mem= 后内核可能把池内存当普通 RAM 分配而与引擎踩踏 (须先实测驱动是否独占该段) | 释放实验程序见交接“内存划分证据链定论”条: 先用 `/etc/gopro/fbsize` 旋钮小步缩池校准参数单位并冒烟转码, 全程可回退; 原厂盘参数不动 |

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
| `assets/webui/{index.html,desktop.css,desktop.js}` | Web 桌面前端: 中文图标桌面 + 拖拽窗口 + 状态小组件 + 操作按钮 |
| `assets/webapi/{status.sh,action.sh,upgrade.sh}` | CGI API: 状态 JSON / 关机重启 / 在线自升级 (覆盖式 v1, 校验+备份+覆盖+重启) |
| `assets/lighttpd.conf.in` | lighttpd 配置模板 (root 运行 + mod_cgi; 构建期替换 `@DOCROOT@`) |
| `../.github/workflows/build-rootfs.yml` | Actions: 矩阵构建两套 rootfs → Release `rootfs-latest` |
| `prepare_disk.sh` | PC 端刷盘 (GPT + 保留区 image0/image1 分段 + ext4 rootfs + 引导层 squash) |
| `install_to_sda1.sh` | 设备端备选安装 (恢复 shell 内解包 + 写 image0/image1) |
| `elf_deps.py` | ELF 依赖收集 (PT_INTERP/DT_NEEDED 闭包), 构建引导层时抽取 busybox 动态库 |
| `assets/bootstrap/init` | squashfs 引导层 init: pivot_root 到 sda1 真实系统, 失败进串口调试 shell |
| `disk_probe.sh` | Debian PC 端只读取证 (image 槽解析+md5、sda1 内容、ATA/SMART 健康) → 输出文本推回仓库分析 |
| `mk_uimage.py` | 厂商 uImage 打包/校验 (hcrc@4 变体) |
| `assets/lib/modules/3.10.12/AR6004/` | 出厂 WiFi 模块 (vermagic 3.10.12) |
| `assets/lib/firmware/{ath6k,ar3k}/` | WiFi/BT 固件 |
| `assets/boot/uImage_arm_gz` | 引导内核 (orsonzou_recovery 构建, 含 initramfs) |
