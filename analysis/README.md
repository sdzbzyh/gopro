# GoPro Supertube (d411) 逆向分析报告

> 分析对象: 仓库 9 个原始文件 (`8mb`, `com15.log`, `recovery.bin`, `uboot.bin`, `uenv.bin`,
> `kernelramfs.gz.uimage`, `rootfs.tar.bz2`, `gopro_rootfs_20170506_0.tgz`, `gopro盒子刷机教程.doc`)
> 目标: 摸清设备/固件全貌, 为移植现代 OS、获取主控文档、评估 RAM 升级做准备。
> 本报告与 `analysis/scripts/` 内脚本可完整复现所有结论。

---

## 0. 结论摘要

| 项目 | 结论 |
|---|---|
| 设备 | GoPro 无线转码/投屏盒, 代号 **supertube01**, 主板丝印 `d411-3-dvt1` (参数区写 D411-2-EVT2, 见 §6) |
| SoC | **ViXS XCode 6 系列** (丝印 `xcode 6406`), 双核 ARM Cortex-A9 (CPUID 414fc091, L2 L310 1MiB) + XCODE 媒体引擎 + ARC600/700 DSP |
| 内存 | 1 GiB **DDR3L-1600 单通道**: 2× **D9PXV = Micron MT41K256M16HA-125:E** (4Gb, 256M×16, 96-ball FBGA), 板上另有 **2 处空焊盘** (可补焊升级, 见 §16.2); U-Boot 报 "Memory Channel 0 presents", Channel 1 缺席 |
| 存储 | SPI NOR **N25Q64 8 MiB** (无 NAND); SATA HDD (**缺失**, `boot from hdd failed`); SD/USB 恢复 |
| 原厂系统 | Buildroot 2013.11 + Linux 3.10.12, 固件版本 **ST1.01.00.00.25** (svn131751/131759, 2016-10-11), Morega Systems (多伦多) 提供底层, GoPro QA 云端配置 |
| 引导 | BootROM → (FW2) → U-Boot 2013.01-rc2-svn105296 (2015-01-13, "XCode6 SDK") → 硬盘 `/boot/uImage_arm_gz` → ext4 `/dev/sda1`; 失败则 NOR 内核 initramfs 自动恢复 |
| 恢复镜像 | `recovery.bin` = `KernelV5.ST1` 容器 (kernel uImage + rootfs squashfs + moregafw squashfs), **固件服务器至今在线** |
| 关键突破口 | 刷机教程 (串口/TFTP), U-Boot env, Sparam 生产参数表, load.sh 硬盘 A/B 双槽格式, 测试模式签名机制, ViXS 驱动/ARC 固件 |

---

## 1. 原始文件清单

| 文件 | 大小 | 识别结果 |
|---|---|---|
| `8mb` | 41,418,460 B | U-Boot `md.b 0x3F000000 0x800000` 文本转储 = 8 MiB SPI flash 镜像 (含 5 处终端噪声, 见 §2) |
| `com15.log` | — | 设备完整启动日志 (串口), boot 链见 §5/§13 |
| `recovery.bin` | 35,191,398 B | 自动恢复镜像 `KernelV5.ST1.01.00.00.25.#######`, 完全破解 (§7) |
| `uboot.bin` | 524,288 B | 社区刷机用 U-Boot 包 (3 个 uImage: FW2 ×2 + "customer4" 版 U-Boot, 2014-09-16), **与 flash 内实际 U-Boot 不是同一构建** (§4/§5) |
| `uenv.bin` | 4,096 B | U-Boot 环境镜像 (社区修改版: `boot_factory`/`shell=default` 等, §5) |
| `kernelramfs.gz.uimage` | 6,414,776 B | NOR 恢复内核 uImage: gzip → zImage + 内嵌 initramfs (§10) |
| `rootfs.tar.bz2` | 65 MB | 社区改造 rootfs (3305 条目, Buildroot + entware/samba, §11) |
| `gopro_rootfs_20170506_0.tgz` | 97 MB | 2017-05-06 打包的硬盘 rootfs: `load.sh` + `orsonzou_recovery` 内核 + 出厂 rootfs 模板 (§9) |
| `gopro盒子刷机教程.doc` | 8.4 MB | 中文刷机教程 (串口/TFTP/SSH/分区), 提取文本见 `analysis/docs/` (§12) |

---

## 2. `8mb` → SPI flash 二进制转换

- 文本格式: `3fXXXXXX: aa bb cc ...` (每行 16 字节, 地址为 SPI 窗口 `0x3F000000+`)。
- **5 处异常**: 3 处重复/乱序行 (4786-4788, 4812-4813, 4822 的 FF 区), 1 行 11 字节 (4785), 1 行 4 字节缺失 (306530, `3f4ad610` 行)。
- 缺失 4 字节位于 **flash 0x4ad611**, 正处于内核 uImage 载荷内 → dcrc 校验失败。
  用 CRC32 的 **GF(2) 线性性**解 32 位线性方程组, 求得缺失字节 = **`99 89 ba e1`** (脚本 `crc32_solve.py`),
  补齐后内核 dcrc `0x37b27ba2` 匹配, **flash 内 7 个 uImage 全部 dcrc 通过**。
- 产物: `analysis/converted/spi_flash_8mb.bin` (8,388,608 B, 246 个 FF 区占位字节, 4 个洞已补)。
- 脚本: `analysis/scripts/md_b_to_bin.py` (含 REPAIRS 表, 可重复执行)。

---

## 3. SPI flash 完整布局 (8 MiB, 已验证)

| 偏移 | 大小 | 内容 |
|---|---|---|
| `0x000000-0x03FFFF` | 256K | 全 `FF` (未用) |
| `0x040000-~0x043000` | ~12K | **结构化表 (未解)**: LE32 地址 `0x40000000/0x40001000`, `55 AA` 标记 @0x40005, 大量反写字符串 (`rruc_tneitca`=active_curr…), 疑为 bootfw/DDR 参数表; U-Boot 打印 `Parameters from bootfw: 00000000 (Invalid)` |
| `0x050000-0x07FFFF` | 192K | 全 `00` |
| `0x080000-0x0FFFFF` | 512K | **U-Boot 槽 A**: FW2 uImage @0x80000 (20,340 B), FW2 uImage @0x88000 (重复), U-Boot uImage @0x90000 (size 0x66fec, load 0x15000000, 结束 0xf702c) + footer (A 槽清零) |
| `0x100000-0x17FFFF` | 512K | **U-Boot 槽 B**: 与 A 逐字节相同, **仅 80 字节差异 @0xf702d-0xf707d** (B 槽 footer: `supertube01_v0.4.p13.svn106230… md5 c83a99ea33dd73fede98458b474af6ef`) — A/B 双槽互备 (upgrade_NOR.sh 逻辑) |
| `0x180000-0x5B4EE3` | 4,411,043 B | **NOR 内核 uImage** `supertube01nor_v0.4.p13_106230` (lzma, load/ep 0x60000000, dcrc 0x37b27ba2) + footer md5 `263eefdfe6fa9bc277f0d98f1fc34c2c` |
| `0x5C0000-0x7CFFFF` | — | 全 `00` |
| `0x7D0000-0x7D01FF` | 512 B | **Sparam 生产参数区** (见 §6; `auto_recovery.sh` 从 `mtdblock2+0x120` 读恢复 URL) |
| `0x7E0000-0x7E001F` | — | `US_003A` 等 reg_domain |
| `0x7E0020-0x7EFFFF` | — | `FF` |
| `0x7F0000-0x7FEFFF` | — | Uparam 区 (本 dump 全 `00`) |
| `0x7FF000-0x7FFFFF` | 4K | **U-Boot env** @0x7FF004 (有效 CRC, 见 §5) |

MTD 分区 (来自 boot 日志): `uboot 0x0-0x180000 | kernel 0x180000-0x7d0000 | Sparam 0x7d0000-0x7f0000 | Uparam 0x7f0000-0x800000`。

---

## 4. 厂商 uImage 头部变体 (重要!)

本设备的 uImage 头与主线 U-Boot **hcrc 与 time 字段互换**:

```
[magic 4][hcrc 4][time 4][size 4][load 4][ep 4][dcrc 4][os/arch/type/comp 4][name 32]  = 64B
```

- 例: flash U-Boot 头 `hcrc=0x26b3839a time=0x54b52b47 (=2015-01-13 01:07:19 UTC)`; `uboot.bin` 内 FW2 `hcrc=0xd65c1bb2 time=0x5417f133 (=2014-09-16)`。
- 解析脚本: `analysis/scripts/decode_uimage.py` (自动 dcrc 校验 + 解压)。
- `uboot.bin` 与 flash 槽 A 对比: FW2 载荷完全相同, 但 U-Boot 本体不同
  (`customer4` 2014-09-16 size 0x53b6c vs `svn105296` 2015-01-13 size 0x66fec), 文件级 41% 字节不同 →
  **社区包 ≠ 板上原装** (教程所谓"贴片版/插针版"差异, 教程称 uboot 可通用)。

---

## 5. U-Boot 与启动流程

### 5.1 U-Boot

- `U-Boot 2013.01-rc2-svn105296 (Jan 13 2015)`, 板型 `Board: XCode6 SDK`, 另有 `U-Boot 2013.01-rc2 for customer4` 字符串; 支持 sf/scsi/usb/tftp/ext2load/fdt/env 子系统; SATA 时钟可调 (`sata_clkfreq` 等); `xcode_serial`、`XCode SD/MMC` 等驱动。
- 内存测试字符串: `Memory Channel[0/1] initialized`、`FAILURE (mem init): Total memory %d MB is less than expected` → U-Boot 可感知双通道, 当前只有 Channel 0 (1 GiB)。

### 5.2 flash env (@0x7FF004, 本 dump 实测)

```
Board_ID=0x1601  ethaddr=E8:FC:AF:BB:2C:31  ipaddr=172.23.10.55  serverip=172.23.10.4
flash_boot_ofs=0x80000  flash_boot_sz=0x80000
flash_kernel_ofs=0x200000  flash_kernel_sz=0x600000     ← 注意: 内核实测在 0x180000, env 写 0x200000 (差异!)
bootfile=uImage_arm_gz
boots=scsi scan;ext2load scsi 0 10000000 /boot/uImage_arm_gz;bootm
eraseenv=dcache off; sf probe; sf erase 7f0000 +10000; dcache on
verifyaddr=0x20000000
```
> boot 日志使用的是 U-Boot **默认 env** (bootver=15000003:73616c66="salf"…), 说明本 dump 的 env 与运行机不同源。

### 5.3 `uenv.bin` (社区包内, 更新)

```
flash_kernel_ofs=0x180000  flash_kernel_sz=0x650000  memsize=0x20000000
bootcmd=run boot_factory
bootargs_factory=shell=default root=/dev/sda1
subcmd=dcache off;sf probe;sf read $loadaddr $flash_kernel_ofs $flash_kernel_sz;dcache on;bootm
```
U-Boot 内还有硬编码串 `dcache off;sf probe;sf read $loadaddr 0x180000 0x650000;dcache on;bootm`、`run set_bootargs;run bootf`、`bootfile_1..12/bootargs_1..12` (多槽启动)。

### 5.4 正常启动链 (来自 com15.log)

```
BootROM → FW2/一级 → U-Boot 2013.01-rc2-svn105296 (XCode6 SDK, DRAM 1GiB DDR1600, SPI N25Q64)
  → "Boot file: uImage_arm_gz" / "loading kernel from HDD" → Linux 3.10.12 (supertube01nor_v0.4.p13_106230)
  → cmdline: earlyprintk loglevel=8 console=ttyS0,115200 rootfstype=yaffs2 mem=255M button=0
             bootver=15000003:73616c66 ethaddr=d4:d9:19:01:88:00
  → SATA "SATA link up" 但 "boot from hdd failed, no device" (硬盘缺失)
  → auto-recovery: SD → USB → net http://supertubes-fw.gopro-platform.com/firmwares/st_images/00010/recovery.bin
  → banner "Supertube018800"; 驱动: SynopGMAC×2, xcode-ahci, sduh EHCI/OHCI/XHCI ("Vixs On-Chip"), xcode_wdt, Morega SPI MTD
```
`shell=default` (factory initramfs init): 挂载 `/dev/sda1` → `switch_root`; `shell=shell` 则直接进 sh (调试入口, 教程利用此点)。

---

## 6. Sparam 生产参数区 @0x7D0000 (字段布局来自 program_PRD_PARAs.sh)

| 偏移 | 字段 | 本 dump 值 |
|---|---|---|
| +0x000 | Eth0 MAC (6) | `E8:FC:AF:BB:2C:31` |
| +0x008 | WiFi MAC | `E8:FC:AF:BB:2C:32` |
| +0x010 | BT MAC | `E8:FC:AF:BB:2C:33` |
| +0x020 | Friendly Name (22) | `supertube` |
| +0x040 | UUID (16) | `6b1a37630b274775b1e47fa8e0150d03` |
| +0x060 | Model No. (22) | **`D411-2-EVT2`** |
| +0x080 | Serial (32) | `D4111424500074` |
| +0x0A0 | Production date | `20141029` |
| +0x0C0 | Production id | `ST_2C310074` |
| +0x0E0 | WiFi SSID | `ST_2C32` |
| +0x100 | WiFi 密码 | (见 dump) |
| +0x120 | 恢复 URL ×2 | `http://192.168.10.100/firmwares/st_images/` `http://supertubes-fw.gopro-platform.com/firmwares/st_images/` |
| +0x300/+0x320/+0x340 | 公钥/种子/签名 (测试签名体系) | 见 §8 TestMode |
| +0x10010 | reg_domain | `US_003A` |
| 0x10000 | ST_DEBUG 标志 (16B) | factory initramfs 读取 |

> **身份矛盾**: 参数区 `D411-2-EVT2` ≠ 丝印 `d411-3-dvt1`; env MAC `E8:FC:AF:BB:2C:31` ≠ cmdline MAC
> `d4:d9:19:01:88:00` (教程示例 `-1 D4:D9:19:01:88:00` 与之一致) → **本 8mb dump 来自另一块/更早的板**。

---

## 7. recovery.bin 完全格式 (已破解 + md5 链全验证)

```
[0x00] 32B ASCII  "KernelV5.ST1.01.00.00.25.#######"
[0x20] 9B         00 02 18 fa | 41 63 e7 c4 | 9b      (u32@0x24=0x4163e7c4, 含义未明)
       ── 第 1 节 (紧接主头) ──
       name(22, NUL填充) "kernel_initrd" @0x29 | size(4 BE)=0x0064F937 @0x3F | data @0x43
       ── 第 N 节 ── (等价于 load.sh 的 [name22][size4][data][md5size=0x0020][md5hex32]:
          md5 段出现在"下一节"头部, 即 md5 跟随其数据之后)
       [00 20][md5hex 32 ASCII][name 22][size 4 BE][data (补齐)]
```

| 节 | 头偏移 | 数据偏移 | 长度 | 内容 | md5 (存于下一节头) |
|---|---|---|---|---|---|
| `kernel_initrd` | 0x00(主头) | 0x43 | 0x64F937 | uImage `supertube01_vST1.01.00.00.25_131` (dcrc OK) | `3270001cf4839c14aaa367910ec2fdec` |
| `rootfs` | 0x64F97A | 0x64F9B6 | 0xC0A000 | squashfs (xz, 1005 inodes, bytes_used 0xC092EE) | `e849a8a69b0ff56124e043e8d9675c3e` |
| `moregafw_tar` | 0x12599B6 | 0x12599F2 | 0xF36000 | squashfs (gzip, 104 inodes, bytes_used 0xF35E6B) | `9cf9245ccd2a3d057ae02a605e6c9e6c` |
| (尾记录) | 0x218F9F2 | — | EOF 截断 | `00` + `supertube01_vST1.01.00.00.25.svn131751##########` + `00` + md5hex `cc19a228e6b86eebdbc5bf40fcbb7fd4` | 未解 (文件即止于此) |

- md5 链 3/3 验证通过 (`parse_recovery.py` 输出)。
- 更早的 `kernel-nor` uImage (dcrc OK) 位于 moregafw squashfs 内 = 其打包文件内容;
  squashfs 尾部之后有 zlib 流 → `analysis/extracted/recovery_tail.bin` (131,072 B, 文件填充/附加数据)。
- 产物: `analysis/extracted/rootfs.sqfs`、`moregafw_tar.sqfs` (切片) → 解包目录:
  - `sqfs_rootfs_ramdisk/` (492 文件): busybox rootfs, `/init` → `exec /sbin/init`, `etc/RootFS_Info` = 2016-10-11 svn131759。
  - `sqfs_moregafw_tar/` (93 文件): 见 §8。
- 脚本: `parse_recovery.py`, `extract_sqfs.py` (需 `pip install --break-system-packages pysquashfsimage`)。

---

## 8. moregafw_tar — 设备"灵魂" (GoPro QA + Morega + ViXS)

| 文件 | 要点 |
|---|---|
| `config.xml` | GoPro QA 配置: catalog `https://firmware-qa-api-20160805.gopro.com/v2/firmware/catalog`, userid `stormypants` / passwd `u2sEPxQAStVPv9Qj`, `api.staging.gopro.com`, FirmwareUpgradePath `/system/morega/`, **TestMode: UseTestCertificates=1, UseUnsignedImageFile=1** |
| `morega_init.sh` | Morega Systems (Toronto) 版权; 测试模式触发文件 `GoProTRANSCODERTESTTRIGGER.TXT`; `create_root_links`; 加载 `xc6drv/rc.xcode6`; NOR 自动升级已禁用 |
| `settings.json.gz` | GoPro 相机设置 schema (GPCAMERA_GROUP_VIDEO/PHOTO/MULTISHOT) — 证明其"转码相机内容"用途 |
| `stubes_main` (8.4 MB), `testapp.tar` (9.3 MB), `BlankScreen.ts` | 主应用/测试应用 |
| `update/` | `supertube01nor_vST1.01.00.00.25_svn131751` (4,294,448 = kernel-nor), `uboot.img` (1,464,979), `upgrade_NOR.sh` |
| `webadmin/*.sh` | wifi/samba/format 运维脚本 |
| `www/` | Angular 管理 UI (chromecast-controller.js, dongle-controller.js, AirPlay 图标) → 支持 Chromecast/AirPlay 投屏 |
| **`xc6drv/`** | **`rc.xcode6` 头注释 "ViXS Systems Inc. Proprietary and Confidential / VIXS xcode6 driver install script"**; 节点 `/dev/vixs`; `xcdrv.ko` 1.88 MB, `xcaud.ko`, `xcvidr.ko`; **`xcode6_arc600.bin` 3.94 MB / `xcode6_arc700.bin` 2.25 MB / `xcode6_p9_pm.bin` 16 KB** → 主控 = ViXS XCode 6, 含 ARC600/ARC700 DSP 核 (丝印 6406 即此) |

**测试模式/解锁**: `home/tools/gen_GoPro_Test_sig.sh` — 用 `ST_Priv_test.pem` 签名 (rootfs 内有 `ST_Public_test.pem`),
DES3(key=`morega`)+base64 封装的 SHA256 签名文件, 写入 U 盘 `GoProTranscoderTestTrigger.txt` 开启测试模式
(90 天有效期, Y2014=16070); `program_PRD_PARAs.sh -E on` 写 ST_DEBUG; 公钥/种子/签名区 @Sparam 0x300/0x320/0x340。

---

## 9. `gopro_rootfs_20170506_0.tgz` — 硬盘 rootfs 与 load.sh

- `boot/uImage_arm_gz`: uImage name = **`orsonzou_recovery`** (社区作者 orsonzou, 与 load.sh 内 "Hello orsonzou" 呼应), lzma, size 6,626,762, dcrc OK。
- **`load.sh` (Morega)** — 硬盘镜像格式 (与 recovery.bin 同构!):
  ```
  硬盘 A/B 双槽: IMG_OFFSET1 = 4096 扇区 (2 MB), IMG_OFFSET2 = 335872 扇区 (164 MB)
  节 = [name 22][size 4 BE][data][md5size 2 BE=0x0020][md5hex 32], head_tail=60
  解析顺序 kernel → rootfs → moregafw_tar (md5 校验)
  mount_squash: squashfs 文件 esquash_rootfs (sda1 上) → /newroot
  ST_DEBUG=ON → mount_rewritable_from_dir (sda1_newroot/tmp_newroot)
  LUKS 加密变体标注 "do not implement on GoPro"; MAXIMUM_SIZE=160M; "Hello orsonzou"
  ```
  → **自动恢复的最终落点**: `auto_recovery.sh` 下载 recovery.bin → `program_firmware.sh` dd 到
  `/dev/sda` 扇区 0x1000 与 0x52000 (A/B 双写 + 坏块扫描) → 重启后 load.sh 解析并切换 rootfs。
- `sda1_newroot/tmp_newroot/`: 出厂 rootfs 目录版 (init, linuxrc, `home/update/{uboot.img,upgrade_NOR.sh,11.bin,up.sh,program_firmware.sh}`, `home/moregafw.tar`, `home/tools/{auto_recovery,program_PRD_PARAs,prepare_sda,gen_GoPro_Test_sig,verify_firmware,repair_badblocks}.sh`, wifi/bluetooth/netdetect/overheat_protection)。
- `etc/os-release`: Buildroot 2013.11; `etc/RootFS_Info`: 2016-10-11 svn131759。

### 关键脚本要点

- **`auto_recovery.sh`**: URL = Sparam+0x120 的基址 + `$(devmem 0xffeefcc0)` bit14-18 (5bit 硬件版本, 格式 `%05d`) + `/recovery.bin`;
  默认 `http://s1.morega.com/gopro/autorecovery/recovery.bin`; 顺序 SD → USB → 网络; `HARDWARE_VERSION=MD-10-0101`;
  通过 `/sys/class/reset/main_dongle_keepalive` 复位 (代码自称 "dongle")。
- **`program_firmware.sh`**: FW1_START_SECTOR=0x1000 (2 MB), FW2_START_SECTOR=0x52000 (164 MB), 坏块扫描/修复, 64K 块 dd + diff 校验。
- **`upgrade_NOR.sh` / `up.sh`**: UBOOT A/B @0x90000/0x110000 (max 458752), NOR 内核 @mtdblock1 (max 6619136);
  版本 schema `ST1.01.00.00.xx` vs 旧 `0.5.p13`; uImage 尾部 name 提取版本号比较。
- **`prepare_sda.sh`**: GPT 分区 — **保留区 352 MB (放 A/B 固件槽) 之后才是 ext4 分区1**。
- **`program_PRD_PARAs.sh`**: §6 参数区完整读写工具 (含 `-z` 全显, `-c` 恢复 URL, `-E` ST_DEBUG, `-R` reg_domain)。

---

## 10. `kernelramfs.gz.uimage` — NOR 恢复内核 + initramfs

- uImage: size 6,414,712, load/ep 0x60000000, gzip, dcrc OK, name `supertube01_vST1.01.00.00.25_131`。
- 解压 → 15,966,400 B ARM zImage (`analysis/extracted/kernelramfs/kernelramfs_raw.bin`);
  **newc cpio @0x637EE4** (initramfs; 0x5440f9 处为假阳性) → 546 文件 → `initramfs_root/` (4.8 MB)。
- initramfs 内容: Morega `init` (proc/sys 挂载 → 读 cmdline → `shell=shell` 直接 sh / 默认挂 `/dev/sda1` → `switch_root /newroot /sbin/init`;
  读 `mtdblock2+0x10000` ST_DEBUG; 超时回退 root=/dev/sda1), `home/tools/` = auto_recovery/program_firmware/prepare_sda/verify_firmware/repair_badblocks。
- flash 内核 (`flash_kernel_vmlinux.bin`, 6,673,024 B) 中 cpio 为假阳性 → NOR 内核本身不带 initramfs (ramfs 由 kernelramfs 镜像提供)。
- 脚本: `decode_uimage.py`, `extract_initramfs.py`。

---

## 11. `rootfs.tar.bz2` (社区版) 与出厂 rootfs

- 3305 条目, Buildroot busybox rootfs, `etc/RootFS_Info` = 2016-10-11 svn131759 (**与出厂 squashfs rootfs 同源**)。
- 社区增改: entware/opkg (aria2 6800 端口), samba, 静态 IP 192.168.1.24, `/system/configs/network/interfaces`, 芒果云等。
- 与 `sqfs_rootfs_ramdisk` 对比可得"出厂 vs 社区"差异清单。

---

## 12. 刷机教程 (`gopro盒子刷机教程.doc`)

- 提取: `analysis/docs/刷机教程_提取文本.txt` (3282 段) + `刷机教程_命令行.txt` (25 条命令); 脚本 `parse_doc.py`。
- 要点:
  - 固件 = uboot + kernel + ramfs + rootfs; recovery.bin 与 update.zip 均含 kernel+rootfs+moregafw;
    moregafw = squashfs 附在 rootfs 之后 (即 §7 容器)。
  - **串口引脚** (外壳底部近螺丝 → 顶部近 SD 卡): `GND, TX, RX, VCC` (TX/RX 交叉), 115200。
  - **TFTP 刷机流程** (在 U-Boot 提示符): `setenv ipaddr 192.168.2.100` → `tftp $loadaddr 192.168.2.1:uboot.bin`
    → `sf erase 0x80000 0x100000` → 双写 `sf write ... 0x80000 / 0x100000` → 校验 → uenv @0x7ff000 →
    `kernelramfs.gz.uimage` @0x180000 (erase 0x620000) → `run boot_tiny_linux`。
  - rootfs.tar.bz2 → 硬盘分区 1 (教程按 4G 分区), 建 `public` + `aria2down`; root/rocky715; aria2 WebUI 6800。
  - entware、samba、SSH (测试模式后)、tinylinux (`shell=shell`) 等玩法。
  - 贴片版 vs 插针版 uboot: 固件兼容, 插针版可改 env。

---

## 13. `com15.log` 启动日志 (要点)

见 §5.4; 补充: CPU `XCode 6 Rev 1`, `CPUID 0x414fc091`, `L2 cache: 1 MiB`, `DRAM: 1 GiB`, `SF: Detected N25Q64`,
`NAND: 0 MiB`, SATA 2 控制器均 `no device`, 恢复 URL 构造与 §14 实测一致, banner `Supertube018800`。

---

## 14. 固件服务器枚举 (http://supertubes-fw.gopro-platform.com, 实测在线)

| URL | 状态 |
|---|---|
| `/firmwares/st_images/00010/recovery.bin` | **200, 与本地 recovery.bin 同文件** (35,191,398 B, KernelV5.ST1.01.00.00.25) |
| `/firmwares/st_images/00001/recovery.bin` | 200, 同上 |
| `/firmwares/st_images/00011/recovery.bin` | 200, 同上 |
| `/firmwares/st_images/00100/recovery.bin` | 200, 同上 |
| `/firmwares/st_images/00000/`, `00101/`, `00110/`, `01000/` | 404 → 硬件版本枚举值为 1-4 (`%05d` 目录名) |
| `/firmwares/st_images/00010/update.zip`, `kernelramfs.gz.uimage` | 404 (服务器只挂 recovery.bin) |
| 目录自动列表 (`/`, `/firmwares/`, `.../st_images/`, `.../00010/`) | HTTP 500 (无 autoindex) |
| HTTPS 版本 | 500 (仅 HTTP) |
| `http://s1.morega.com/gopro/autorecovery/recovery.bin` (脚本默认 URL) | 失效 (域名/服务已下线) |
| `https://firmware-qa-api-20160805.gopro.com/v2/firmware/catalog` | 失效 |

→ **可固化的唯一在线设备文件 = recovery.bin (4 个硬件版本目录同一份)**; 其余升级资源需另寻 (update.zip 未挂出)。

---

## 15. 网络调研: 主控与设备背景

- **ViXS XCode 6400 系列** (2013-09 发布, PR): 业界首款原生 HEVC/H.265 10-bit SoC;
  **双核 ARM Cortex-A9 MPCore @ 7,000 DMIPS** + 媒体处理器阵列 8,400 DMIPS; 4Kp60 (Main10) 解码, 10 路 HD 解码,
  6 路 720p30 / 4 路 1080p30 转码, 6 路并发推流; **XConnex MoCA 2.0**; OpenGL ES 2.0 GPU;
  **"Optimized DDR3 platform memory"**; 40 nm; Xtensiv 软件套件 (DLNA)。客户样片 2013 Q4, 量产 2014 Q2。
- **XCode 6000 家族** (2012-09): 6210 (STB 网关), **6308 (媒体流网关/NAS — 最接近本设备用途)**, 6410 (HEVC 4K),
  6400 (HEVC Main10 4Kp60), 后续 6800 (2015, 12-bit HDR)。丝印 `6406` 对应 6400 系列衍生 SKU。
- 检索 `supertubes-fw.gopro-platform.com` / "supertube gopro" 无公开社区资料 → 设备为小众/未发售渠道产品
  (GoPro 2016 年前后 QA 环境痕迹, 教程与 rootfs 为玩家社区产物)。
- 公开可得文档: **ARM Cortex-A9 TRM (r4p1, DDI 0406/0407 系列)**; ViXS SoC 本身无公开 datasheet (需 NDA/已归档),
  但固件内寄存器与驱动符号 (§16) 可反推。

---

## 16. 主控文档与 RAM 升级评估

### 16.1 可获取的文档路径

| 层次 | 资料 | 状态 |
|---|---|---|
| CPU 核 | ARM Cortex-A9 TRM r4p1 / ARMv7-A ARM (DDI 0406) | 公开 (documentation-service.arm.com) |
| SoC 外设 | ViXS XCode 6 datasheet / TRM | **无公开渠道** (ViXS 已于 2019 前后倒闭, 文档散佚; 需 Wayback/前员工/授权渠道) |
| SoC 替代信息 | 固件内驱动符号与寄存器 (见下) + U-Boot/内核源 (Linux 3.10 vendor tree) | 本仓库已可逆向出大部分 |
| 关键寄存器 | `0xffeefcc0` (硬件版本, bit14-18), DRAM init `Board 0x1601`, `Memory Channel 0/1`, `/dev/vixs`, `xcode-ahci` | 已知 |

### 16.2 RAM 升级评估 (已按实物丝印更新)

- **颗粒确认**: 丝印 `D9PXV` = **Micron MT41K256M16HA-125:E** — 4Gb (256M×16) **DDR3L-1600** (1.35V), 96-ball FBGA (9×14mm)。
  现状 = 2 颗 × 4Gb = **1 GiB**; 主板另有 **2 处空焊盘**。
- 升级路径 (风险从低到高):
  1. **补焊 2 处空焊盘** (同款 D9PXV, 便宜易得) → 预期 **2 GiB**; U-Boot 已有双通道探测逻辑, 上电看是否打印 `Memory Channel 1 presents` 即验证; 注意 U-Boot 有 "Total memory less than expected" 校验分支, 若 strap 密度表不含 2G 配置需改 env/表。
  2. **4 颗全换 8Gb x16** (MT41K512M16, 需确认仍为兼容 96-ball 封装与板上走线等长) → 理论 **4 GiB**; 内核无 LPAE 但 32-bit 物理寻址上限即 4 GiB, `HIGHMEM=y` 已开, 风险最高。
  3. **软件侧零成本**: 现 cmdline `mem=255M`、uenv `memsize=0x20000000` (512M) 均远低于物理 1 GiB → 新系统 bootargs 不写 `mem=` 即可用满 1 GiB (移植套件已如此处理)。
- 即使不换颗粒, 仅放开 `mem=` 立刻多用 ~750 MB。

### 16.3 移植专用逆向补充 (为 `port/` 服务)

- 内核 `.config` 已从 IKCONFIG 提取: `analysis/extracted/kernelramfs_config` (启动内核, KALLSYMS_ALL) 与 `flashkernel_config` (NOR p13 内核); 运行设备上亦可 `/proc/config.gz`。
- **启动方式 = ATAGS (无 DTB)**, `CONFIG_MACH_XCODE6_SDK`, CROSS_COMPILE=arm-eabi-; bootargs 由 U-Boot CMDLINE_EXTEND 拼接。
- **无 CGROUPS / USER_NS / SECCOMP** → 用户态选型排除 systemd, 采用 Alpine(OpenRC)/Debian(sysvinit)。
- 驱动清单: `SATA_VIXS_AHCI`, SynopGMAC(DesignWare GMAC), `MMC_XCODE_SDH`, XHCI/EHCI/OHCI+`USB_SDUH_HCD`, WiFi=**ath6kl USB (out-of-tree 模块+固件已提取入 `port/assets/``)**, BT=AR3k。
- U-Boot `boot_hdd1` 路径: `scsi read ... 0x1000; cp.b 0x2000001a ...` → **跳过 26B 头 (name22+size4) 后 bootm**, 即 HDD 固件槽 (load.sh 同款镜像) 直接可启动。
- `orsonzou` HDD 内核与 `kernelramfs` 恢复内核**同源但不同构建** (尺寸同为 15,966,400, md5 不同, 均含 initramfs cpio@0x637EE4)。
- **移植套件 → `port/README.md`** (rootfs 构建、刷盘、WiFi、RAM 升级、主线评估、救砖)。

---

## 17. 未解问题 / 下一步

1. 主头 u32 `0x4163e7c4` (非 6 个显然候选的 crc32) 与尾记录 md5 `cc19a228…` 覆盖范围。
2. flash `0x40000` 结构化表 (bootfw? DDR 训练数据?) 与 `Parameters from bootfw: (Invalid)` 的关系。
3. FW2 (20 KB ARM 裸码, 内含 NAND 型号表) 的确切角色与入口。
4. 硬盘实物验证: A/B 槽 + esquash_rootfs 实际布局 (load.sh 逻辑 vs recovery.bin 容器已同构)。
5. 固件获取: update.zip / 全量包 (catalog API 已死, 可试 Wayback Machine 抓取 supertubes-fw 快照)。
6. 移植路线 (初判): U-Boot 可用 + SATA/USB/网卡驱动齐全 + mem 可放开 → 起 armhf/ARMv7 现代用户态
   (Debian/Alpine armhf) 最现实; 卡点在 XCode 6 媒体引擎 (无上游驱动, 仅编解码不需要可绕开) 与
   `xcode-ahci`/USB "Vixs On-Chip" 等私有驱动继续用原内核模块或逆向。
7. 移植硬件阶段进行中: 转码链路 (xct/XCode 6406) 调试状态、固件已证正常、图跑无输出未解,
   以及"恢复原厂固件取干净基线"计划 → `analysis/docs/HANDOFF-2026-12-19-硬件转码与原厂恢复.md`。

---

## 18. 脚本与再生命令

| 脚本 | 用途 |
|---|---|
| `analysis/scripts/md_b_to_bin.py` | `8mb` → `converted/spi_flash_8mb.bin` (含 5 处修复 + CRC 补字节) |
| `analysis/scripts/crc32_solve.py` | CRC32 GF(2) 求解缺失字节 (自测通过; 恢复值 99 89 ba e1) |
| `analysis/scripts/decode_uimage.py` | 厂商 uImage 头解析 + dcrc + 解压 |
| `analysis/scripts/parse_recovery.py` | recovery.bin 结构 + md5 链验证 + 切片 |
| `analysis/scripts/extract_sqfs.py` | squashfs 切片+解包 (`pip install --break-system-packages pysquashfsimage`) |
| `analysis/scripts/extract_initramfs.py` | 镜像内定位/提取 newc cpio |
| `analysis/scripts/parse_doc.py` | 旧版 .doc UTF-16LE 文本提取 |

```bash
python3 analysis/scripts/md_b_to_bin.py                 # 8mb -> spi_flash_8mb.bin
python3 analysis/scripts/parse_recovery.py recovery.bin  # 结构 + md5 链
python3 analysis/scripts/extract_sqfs.py recovery.bin analysis/extracted
python3 analysis/scripts/decode_uimage.py kernelramfs.gz.uimage 0 --extract /tmp/kr.gz
python3 analysis/scripts/extract_initramfs.py /tmp/kr.gz.gz analysis/extracted/initramfs.cpio analysis/extracted/initramfs_root
```
