# port/tools — 主机/设备工具（2026-12-25 补齐）

上机验证全部走这里的产物（总操作见 `analysis/docs/实机验证手册-2026-12-25.md`）。

## C 工具（设备 ARM 侧，构建：`sh build_device_tools.sh`）

| 工具 | 作用 | 关键用法 |
|---|---|---|
| `sps_scan.c` | 设备侧（无 Python）解析 GOPR*.mp4 的 avcC 与 Annex-B 流的 SPS/PPS 全字段 | `sps_scan file.mp4 [...]` |
| `xc6_probe.c` | `/dev/vixs/xcodedrv` 健康探测（major/节点/open）+ 门控原始 ioctl | `xc6_probe health`；`XC6_PROBE_UNLOCK=1 xc6_probe ioctl 0x29` |
| `xc_pod_replay.c` | stubes 风格 POD 结构回放（ABI §30.2/§32.3）：openclose 通路自检 + 单发门控回放 | `xc_pod_replay openclose`；`XC_REPLAY_UNLOCK=1 xc_pod_replay replay <cmd_hex> [op] [argA] [argB]`（cmd 必填，不猜） |

构建前提：PC 上 `sudo apt install gcc-arm-linux-gnueabihf`；脚本同时做语法检查与 x86 主机冒烟构建（`out/host/`，仅 PC 用），`out/` 整目录已 gitignore（一次性产物，不入库）。

## 设备脚本（源码在 `port/assets/hardware/ref_*.sh`，打包进工具包的 `scripts/`）

| 脚本 | 用途 | 门控 |
|---|---|---|
| `ref_health_check.sh` | 只读健康判定（Firmware/probe Leave/Oops 证据 + 启发式结论） | 无（只读） |
| `ref_driver_repair.sh` | order-8 半死驱动复活：drop_caches+compact→rebind（优先）/rmmod+insmod→验→补 mknod | `CONFIRM_REPAIR=1` |
| `ref_transcode_baseline.sh` | E2 转码基线：健康预检+后台 xct+轮询 result+stall 判读 | `FORCE=1` 可跳过预检 |
| `ref_test_mode.sh` | E3 TEST MODE 触发器准备（写 trigger 文件，不自动重启） | `CONFIRM_TESTMODE=1`，默认干跑 |
| `ref_driver32_swap.sh` | E4：`.58↔.32` 整套换装（先备份验 md5 再装；p9 保持不动） | `status` 只读；换装要 `CONFIRM_DRIVER32=1` |
| `ref_collect.sh` | 只读证据打包（dmesg/mounts/lsmod/文件 md5/日志尾→tar.gz） | 无（只读），参数为实验 label |

六脚本的共同红线：不整跑 `rc.xcode6`、不加载 xcvidr/xcaud、不杀 stubes_main、不往 `/lib` 放 glibc 库。详见实机验证手册 §3。

## 既有工具

- `sps_probe.py` — PC 侧 Python 版 SPS 探针（`sps_scan` 的基准实现，E6 对照用）。
