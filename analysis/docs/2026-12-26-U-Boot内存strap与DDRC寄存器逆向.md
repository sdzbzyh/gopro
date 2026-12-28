# U-Boot 内存通道 strap 与 DDRC 寄存器逆向（2026-12-26）

背景：补焊内存后 U-Boot 仍只认 Channel 0 / DRAM 1GiB。硬件审计（丝印、焊接目检、外配、
电压、M8/H1/L8 电阻策略、CS#(L3) 成网与对地对称）已全部排除通道 1 侧异常，详见
`HANDOFF-2026-12-19-硬件转码与原厂恢复.md` 中 2026-12-26 扩容系列条目。本文件记录
软件侧逆向结论：通道有无由一颗 MMIO strap 状态寄存器的位决定，含寄存器地图与
下一步只读回读清单。

## 镜像与定位方法

- `uboot.bin` 第二阶段 uImage 位于文件偏移 `0x10000`，load/entry=`0x15000000`，
  大小 `0x53b6c`；主镜像代码自文件偏移 `0x8000`（VA `0x15008000`）起（与
  bdinfo 的 reloc 基址 `0x15008000` 吻合），`0x0–0x8000` 为低级初始化代码。
- 代码为 ARM 模式 + PIC 风格寻址：字符串/全局地址用
  `ldr rX,[pc,#imm]` 取**相对偏移**、`add rX,pc,rX` 合成。因此字面量池里不存在
  指向字符串的绝对 VA，直接指针扫描必然零命中（此前多轮扫描的结论即源于此）。
- 用 BL（带链接分支）目标直方图发现函数入口：全镜像共 686 个 distinct BL 目标，
  最高频 `0x15017890`（632 次调用）为 printf。各关键字符串的引用点用
  「回溯 ldr+add 对求合成地址」定位（link 时间 VA = add 指令地址+8+字面量有符号值）。

## 关键函数

| 地址 | 作用 |
|---|---|
| `0x1500930c` | 通道 presents 判定 + 总尺寸计算（返回两通道尺寸和）；包装函数 `0x150093a4` 调用后把返回值存入 gd/bd `+0x38` 字段 |
| `0x1500b61c` | dram_init 汇总段：打印 Memory Init Board / Ver / Speed、Top of RAM、DRAM: |
| `0x1500c234` | bdinfo 的 memint info / version / speed 打印段 |
| `0x15010514`（约） | ViXS 内存探测/测试大函数：向 DDRC 通道寄存器写 `0xDEADBEEF` 回读验证、读尺寸寄存器、打印 `Memory Channel[x] initialized, size: 0x%x`，并含 present test（alias 检查）与 UDM/LDM、数据线、地址线测试段。疑为无参 `mtest` 的实现体（help 文本仍是标准措辞） |

## 寄存器地图（MMIO）

| 地址 | 名称 | 本机实测/来源 | 说明 |
|---|---|---|---|
| `0xFFEE90E0` | boardinfo word1 | `0x16010201`（bdinfo 输出） | 高 16 位即 Board_ID `0x1601`（Memory Init Board 打印取 >>16）。低 16 位 `0x0201` 字段含义未定（bits8-10 提取函数在 `0x150093ec`，`ubfx #8,#3` 对本机值=2，未找到其调用者，可能经结构体函数指针调用） |
| `0xFFEE90E4` | boardinfo word2 | `0xa3fa0500`（bdinfo 输出） | Memory Init Ver 三段：`>>28`=10、`bits20-27`=63、低字节=0。presents() 用它选判定路径（见下） |
| `0xFFEE90E8` | version reg | `0x15000003`（bdinfo 第三行） | bdinfo `-> version` 的来源 |
| `0xFFEE90F4` | **channel present flags** | 待回读 | **门控寄存器**：bit0→Ch0 presents，bit1→Ch1 presents |
| `0xFFEE0270` | speed select | bits29:28=`3` | ==0x30000000 时打印 1600MHz，否则 800MHz（两处打印代码一致） |
| `0xFFEFC000` | DDRC0 probe reg | — | 探测函数写 `0xDEADBEEF` 回读的寄存器（通道 0 控制块基址 `0xFFEFC000`） |
| `0xFFEFC3F0` | DDRC0 size reg | — | 尺寸寄存器，`值+1` 为通道 0 尺寸计数值 |
| `0xFFEFD000` | DDRC1 probe reg | — | 通道 1 控制块基址 `0xFFEFD000`，同上 |
| `0xFFEFD3F0` | DDRC1 size reg | — | 通道 1 尺寸寄存器 |

说明：`0xFFEE9xxx` 是编译器对 strap 状态块的合成基址（字面量 `0xffee9fff`），
各字段经负偏移访问；DDRC 两通道控制块基址字面量为 `0xffefcfff`/`0xffefdfff`。

## presents()（`0x1500930c`）判定逻辑

伪代码（自反汇编还原）：

```
regA = *(0xFFEE90E4)            // word2 = 0xa3fa0500（本机）
if ((regA & 0xF0000000) > 0xA0000000)        goto STRAP_PATH;
if ((regA & 0x0FF00000) <= 0x03D00000)       goto ALT_PATH;
STRAP_PATH:
  flags = *(0xFFEE90F4)
  if (flags & 1) { printf("Baord: Memory Channel 0 presents."); size0 = *(0xFFEFC3F0)+1; }
  if (flags & 2) { printf("Board: Memory Channel 1 presents."); size1 = *(0xFFEFD3F0)+1; }
  return size0 + size1
ALT_PATH:  // 旧版板级：无条件读两通道尺寸寄存器求和（不查 flags）
  return (*(0xFFEFC3F0)+1) + (*(0xFFEFD3F0)+1)
```

本机 word2=`0xa3fa0500`：高 nibble `0xA0000000` 不大于阈值；
`0x03F00000 <= 0x03D00000` 不成立 → 走 **STRAP_PATH**。
即本机是否打印 Channel 1 presents、是否计入第二通道尺寸，**完全由
`0xFFEE90F4` 的 bit1 决定**，与颗粒在否、DDRC1 尺寸寄存器无关（尺寸是被
flags 选中的）。

## strap 寄存器的可写性

对全镜像扫描「以 strap 块偏移（-0xf1f/-0xf1b/-0xf17/-0xf0b）为目标的 str 指令」：
**无任何命中**。即没有任何代码写 `0xFFEE90F4`（及其邻域）。结合其命名为
boardinfo/strap 状态块，定性为**复位时由硬件 strap 输入锁存的只读状态寄存器**：
软件运行时改不了（待回读实测验证 bit1 现值）。

## 下一步：只读回读（U-Boot `md.l`，禁止写 DDRC 寄存器）

设备在 U-Boot 提示符执行，全部只读：

```
md.l 0xffee90f4 1
md.l 0xffee90e0 1
md.l 0xffee90e4 1
md.l 0xffee90e8 1
md.l 0xffefc000 1
md.l 0xffefd000 1
md.l 0xffefc3f0 1
md.l 0xffefd3f0 1
```

预测与分流：

- `0xFFEE90F4` bit1=0 且 `0xFFEFD3F0`=0 或与通道 0 不对称 → strap 硬件门控
  坐实：需要找板上喂给该状态位的选配电阻/strap 输入（SoC 侧），或改走
  「另一条路」（见下）；同时证明只换 env/不重刷固件无法启用通道 1。
- `0xFFEE90F4` bit1=1 → 与 presents() 逻辑矛盾，须复查（可能此寄存器另有
  写入者或路径选择读的是不同地址），回传后重新核对反汇编。
- DDRC1 尺寸寄存器已是非零而 flags bit1=0 → 说明训练其实发生过、是被
  presents 判定丢弃的，软件空间（改返回值/头部注入）值得评估。

另一条路（仅在 strap 路径确认无解时考虑，且受 NOR 只读红线约束）：
在 RAM 中运行时 patch 的可行性需另行评估（改 presents 返回值的前提是
DDRC1 已被训练；若训练根本没跑 ch1，软件无米下锅）。同理，patch
`0xFFEE90F4` 读取代码属于改固件，不在当前授权范围内。

## 未决项

- word1 低 16 位 `0x0201` 的字段划分（可能为 rank 数/颗粒数编码，
  `0x150093ec` 的 ubfx getter 未找到调用者）。
- 尺寸寄存器单位（`值+1` 求和入 gd/bd `+0x38`，后续对齐/换算未完全追清，
  不影响门控结论）。
- `0x15010514` 函数确切入口及它在 `mtest` 中的调用关系（无参 mtest 首屏实测待回传）。


## 附：是否存在类 SPD 的 EEPROM 芯片？（2026-12-26 追问核查）

结论：**没有证据表明存在类 SPD 的 EEPROM 参与内存配置；`0xFFEE90F4` 更像
SoC 片内 strap 状态寄存器**，其值由硬件在复位时从 strap 引脚/熔丝锁存。
核查三项（2026-12-26 沙箱实测）：

1. **数据来源形态**：boardinfo/present 标志由代码**直接读 MMIO 寄存器**
   `0xFFEE90E0` 块获得，不是软件从 I2C 读入 RAM 的结构体。若是 SPD 式
   EEPROM，早期代码必须以 I2C 读通道把数据搬进内存，数据形态不符。
2. **两级固件均无 I2C/EEPROM 读取路径**：对 stage2 与第一阶段 FW2 的全部
   字符串做 `eeprom/spd/i2c` 关键词扫描，**零命中**（连通用 I2C 命令的
   字符串都没有，本构建未编入 I2C 支持）。FW2 经字符串确认是 NAND 闪存
   加载器（内容为 NAND 颗粒型号表），其 MMIO 访问集中在 NAND 控制器
   （`0xFFEF0Exx`）等区域，字面量池中无 `0xFFEE90E0/F4` 与 DDRC 块地址。
3. **无软件写者**：stage2 全镜像（含头部 0x0–0x8000 区）对 strap 块偏移
   的 str 指令扫描为零命中；即没有任何一级固件代码写 `0xFFEE90F4`，
   其值只能由硬件锁存。

因此改 bit1 的硬件落点应在 **SoC 的 strap 引脚侧**：板上喂给对应
strap 球的上下拉/选配电阻（可能在 SoC 周边的电阻排/0Ω 选项位上）。
板上若另有 8 脚小 EEPROM，它与本内存配置无关（固件不读）；如要彻底
排除，拍一张 SoC 周边 EEPROM（若存在）的位号即可，但代码侧已无其事。


## 附二：运行态只读回读结果（2026-12-26 续跑，用户 U-Boot 实测）

```
0xffee90f4: 00000001      <- bit0=1, bit1=0：strap 门控实测坐实
0xffee90e0: 16010201      <- 与 bdinfo 一致
0xffee90e4: a3fa0500      <- 与 bdinfo 一致
0xffee90e8: 15000003      <- 与 bdinfo 一致
0xffefc000: 00000000      <- DDRC0 probe reg（训练后）
0xffefd000: a8148c81      <- DDRC1 同偏移 reg
0xffefc3f0: 3fffffff      <- DDRC0 size reg = 0x3FFFFFFF，+1 = 0x40000000
0xffefd3f0: a8148c81      <- DDRC1 size reg，与其基址 reg 同值
```

定性：

1. **`0xFFEE90F4` bit1=0 实测确认**：firmware presents() 逻辑与运行态 strap 值
   完全一致，通道 1 未放行是 strap 硬件配置所致，非颗粒/焊接/走线问题。
2. **尺寸寄存器单位定死**：DDRC0 size reg `0x3fffffff`，+1 = `0x40000000` = 1GiB
   的字节数减一表示（值 = 尺寸字节数 - 1），与 presents() 的 `+1` 求和吻合。
3. **DDRC1 块未初始化**：基址 reg 与尺寸 reg 同读 `0xa8148c81`，不是有效尺寸，
   呈未使能/未时钟区块的浮空图案。训练（FW2 阶段）从未配置通道 1，这与
   strap bit1=0 一致：改 strap 后训练是否由 FW2 按位自动展开 ch1，需翻转
   前另行评估（见风险提示）。
   　
续跑下一步：①补读邻域寄存器画 strap 块全图（`md.l 0xffee90ec 3`、
`md.l 0xffee90f8 2`）；②在 SoC 周边找喂 `0xFFEE90F4` 各 bit 的 strap
上下拉电阻组（bit0 拉高/bit1 拉低的一对同类电阻最可疑），**先识别备份
原状再考虑翻转**；③翻转前评估后果：若 FW2 按 strap 位训练双通道，
U-Boot 将报 2GiB、`memsize` 与生成的 `mem=` 随之变化，fb 池与系统段
划分须按既有内存结论重新校准（红线：先小步、冒烟、留回退）。


## 附三：strap 块邻域回读与消费者扫描（2026-12-26 续）

用户补读：`0xFFEE90EC`=`0a060a3f`、`0xFFEE90F0`=`01090000`、
`0xFFEE90F8`=`00000000`、`0xFFEE90FC`=`00000000`。strap 块全图：

| 地址 | 值 | stage2 消费者（规范寻址扫描）|
|---|---|---|
| `0xFFEE90E0` | `16010201` | `0x1500b244`：取顶字节与 `0x17` 比对做板级族判断（本机 `0x16` 不命中）；dram_init 打印 Board_ID（>>16） |
| `0xFFEE90E4` | `a3fa0500` | presents 路径选择（两处副本共用同一阈值逻辑）；Memory Init Ver 字段来源 |
| `0xFFEE90E8` | `15000003` | bdinfo version 打印；`0x1500bb58` 另有读取 |
| `0xFFEE90EC` | `0a060a3f` | **无消费者**（规范基址+负偏移形式全镜像扫描零命中） |
| `0xFFEE90F0` | `01090000` | **无消费者**（同上） |
| `0xFFEE90F4` | `00000001` | presents() `0x1500930c` 与另一处内联副本 `0x1500ca34`（同样先查 90E4 路径、再以 bit0/bit1 选 DDRC0/1 尺寸寄存器求和，后者续用总尺寸做打印/传参） |
| `0xFFEE90F8` | `00000000` | `0x15025fb0`/`0x15025fbc` 两处读取，本机值为 0 |
| `0xFFEE90FC` | `00000000` | 未见读取 |

判读：`90EC/90F0` 两词在本版 stage2 中无读者（可能供 FW2、内核驱动或硬件
直接使用），不影响通道门控结论。整个 `0xFFEE90E0` 块是 SoC 的板级
strap/ID 寄存器组：板级族（顶字节）、版本、控制器选项与通道存在标志
全部由复位 strap 锁存。猎 strap 电阻的范围就是喂这一整块的板上
上下拉电阻群（预计在 SoC 周边成组出现），其中 `90F4` 的 bit0/bit1
对应一对同类 strap 输入（现一高一低）。


## 附四：训练出处深挖——stage2 无训练代码，FW2 载荷不透明（2026-12-27）

为回答「谁决定只训练通道 0」，对 stage2 做了 DDRC/strap 基址加载点全量扫描
（字面量值 ∈ {`0xffee9fff` strap 块、`0xffefcfff` DDRC0、`0xffefdfff` DDRC1、
`0xffee0fff` 速度寄存器及各自直址基址，ARM 模式逐字解码）：

- **stage2 主镜像（`0x15008000` 起）碰 DDRC 基址的只有三处**：presents()
  `0x1500930c`、其逻辑副本 `0x1500ca34`、ViXS 探测大函数 `0x15010a44` 段——
  全部是**读尺寸寄存器**（探测函数额外写 `0xDEADBEEF` 回读验证），
  **没有任何对 DDRC 配置寄存器的编程写入序列**。
- **stage2 头部**（`0x15000000–0x15000328` 向量+低级初始化）：仅时钟/PLL 类
  MMIO 操作（基址 `0xFFEEBxxx/0xFFEEFxxx` 等），无 DDRC/strap 基址，
  末尾经寄存器表 `mov pc,r5` 跳入主镜像。
- 结论：**DDRC 训练（或硬件自动训练序列触发）发生在 stage2 之前**，
  即第一阶段 FW2 或更早的 Boot ROM 阶段完成，stage2 只是读音频尺寸汇报。

FW2 载荷（两份副本，payload `0x4f74` 字节）初探：含明文 NAND 颗粒型号表
（表在载荷尾部），但代码部分各种模式扫描均不成立——ARM/Thumb LE 与 BE
的 BL 目标直方图皆为空（≤6 个孤立命中）、Thumb MOVW/MOVT 构造总数为 0、
`0xFFEE`/`0xFFEFC000` 位段字面量（2 字节步长全扫）零命中、无 gzip/zlib/xz/
lz4 魔数。判定为**编码/压缩或表驱动的加载 blob**，其内部训练逻辑无法以
常规反汇编检视；继续深挖需先识别其编码格式，投入产出比低。

与运行态证据合并定论：通道数决定在 stage2 之前（FW2/ROM 阶段）按
motion strap 状态 `0xFFEE90F4` bit1 做出，bit1 本身在板级电阻试验
（五组 3.3k 下拉→上拉、全断电）下纹丝不动（见附二、交接试验记录），
指向 SoC 熔丝/硬配置。**2GiB 在现授权边界内（不写 NOR、不改固件）
无可行路径**；唯一理论通路是修改 FW2/stage2 固件（触红线，另行决策）。


## 附五：六组复测与测试覆盖更正——六字无变化，但窗口太窄（2026-12-27）

用户本轮补测 `R202→R203`、`R200→R201`（原上拉改下拉，新方向），并复测
`R199→R198`、`R197→R196`、`R195→R194`、`R216→R217`，每次
`md.l 0xffee90e0 6` 六个字均为基线
`16010201 a3fa0500 15000003 0a060a3f 01090000 00000001`。

方法学更正（用户指出，成立）：该命令只读 24 字节，排除 `90F8/90FC`、
`9000/9004`、`9140/9240`、速度寄存器 `0xFFEE0270` 与全部 DDRC，
证明力仅限「这六个字没变」，不能证明所动电阻对配置空间无影响；
本轮作为搜索试验不合格，其「电阻无效」外推作废。

同时复核 presents（`0x1500930c`）逻辑确认：stage2 的通道数决策只读
`90E4` 两段掩码（`&0xF0000000` 与 `&0x0FF00000` 对阈值
`0xA0000000`/`0x03D00000`）做路径选择、`90F4` bit0/bit1、
DDRC0/1 尺寸 `0xFFEFC3F0`/`0xFFEFD3F0`——故 `90E4+90F4` 不变时
stage2 必仍报 1GiB，此半边结论可靠；但若某电阻改的是 FW2 训练
输入或 strap 页内其它锁存位，六字读数看不见。

stage2 访问 strap 页（`0xFFEE9000`）的偏移全表（本日扫描八个基址
加载点：`0x1500930c`、`0x1500a3d4`、`0x1500b240`、`0x1500b694`、
`0x1500bb54`、`0x1500c23c`、`0x1500ca34`、`0x15010c30`）：
`9000`（控制）、`9004`（低 5 位被探测函数用作别名测试移位量）、
`90E0`、`90E4`、`90E8`、`90F4`、`9140`、`9240`（均带读写）；
`90EC/90F0/90F8/90FC` 无 stage2 读者。速度寄存器 `0xFFEE0270`
（bits29:28 == `0x30000000` 打 1600MHz）被 13 处读取。

新协议（见交接本日条目）：基线整套 `md.l`（9000×4、90E0×8、
9140、9240、0270、DDRC0 尺寸）+ `crc32 0xffee9000 0x1000`
指纹连跑两次验稳（镜像命令表含 crc32）+ 每翻一颗时同时核开机行
（`Memory Channel x presents`、`Memory Channel[x] initialized`、
`Memory Init Speed`、`DRAM:` 总量）。开机行是地基：训练若变化，
该行必变，不依赖任何寄存器猜测。


## 附六：上一轮说法逐项复核与降级（2026-12-27）

应用户问「上面的内容是否可靠」，逐项回代码复验，结果分级：

- **A 级（当日直接反汇编实证）**：presents（`0x1500930c`）决策输入仅
  `90E4` 两掩码、`90F4` bit0/bit1、DDRC0/1 尺寸（`0xFFEFC3F0`/
  `0xFFEFD3F0`，各 +1）；包装器 `0x150093a4` 调 presents 后把结果存
  `[gd+0x38]` 并返回 0；prints 串确切为
  `Baord: Memory Channel 0 presents.`（原文拼写 Baord）与
  `Board: Memory Channel 1 presents.`；dram_init 打印
  `Memory Init Board: 0x%04x`、`Memory Init Ver: %d.%d-%d`、
  `Memory Init Speed: 800/1600MHz`、`Top of RAM usable for U-Boot at: %08lx`
  （后者参数即 presents 结果变换值）；`crc32` 命令存在，处理函数
  `0x150119a4`：`crc32 address count [addr]`，两参 hex 解析、count 为字节数、
  内部调 `0x15036a40` 计算——`crc32 0xffee9000 0x1000` 语法成立。
- **A- 级（链路有一环静态无法闭合）**：「90E4+90F4 不变 stage2 必报 1GiB」：
  dram_init（`0x1500b61c`）以函数指针表循环 `blx` 调用、包装器在表
  `0x1504d590` 中为最后一个非零项（其后即 0 终止符），结果存 `+0x38`
  后被读作总尺寸；但循环基址取自全局槽 `+0x98`，其文件初值
  `0x1500b2b8` 指向代码而非表，运行时应被改写为该表——此步静态未证。
  经验侧用户多次开机均 1GiB，与此一致。
- **B 级（模式受限的搜索结论）**：strap 页偏移表（9000/9004/90E0/90E4/
  90E8/90F4/9140/9240）八个加载点逐个手工核过following指令，存在性可靠；
  完备性仅限「pc 相对字面量 -1 基址」模式，未覆盖经辅助函数传指针、
  `mvn` 合成基址（头部即有此例）等访问形态。
- **更正/收回**：①速度映射：`0xFFEE0270 & 0x30000000 == 0x30000000` 时
  打印 **800MHz**、否则 1600MHz（`0x1500b6e8` 等值路径），与早前文档
  继承记载相反，仅相等性比对不受影响；②收回「训练变化必在开机行露头」：
  FW2 若只训练通道 1 而 bit1 仍 0，presents 不计数、总量行不变，
  `Memory Channel[x] initialized` 是否开机出现亦未证（探测子程序
  `0x15010514` 无静态表项、仅内部自调用，开机/命令归属未定）；
  补测须加读 `0xffefd3f0`/`0xffefd000`（基线浮空图案 `a8148c81` 类，
  已训练则为确定值 `7fffffff` 等）；③整页 crc32 首跑可能遇未实现偏移
  卡死（纯读，断电可恢复），改为阶梯范围 `0x100→0x300→0x1000`
  每档连跑两次验稳；④9140/9240 为 stage2 回写的 RW 寄存器，
  其回读反映编程后状态，strap 效应可能被掩盖。


## 附七：最终一轮协议——先验稳所有页，再拆板逐颗测（2026-12-27）

用户要求：动电阻拆焊极其费劲，最多再测一轮，必须一次确定每颗电阻
引起的寄存器确切变化，此后不再盲试。据此定两阶段协议，拆板只一轮：

**阶段 A（不拆板，基线验稳）**：对 stage2 访问过的全部候选页逐页整页
指纹连跑两次，分类为「crc 稳定页 / 易变页（双 dump 找易变词）/
卡死页（排除并记录）」。候选页：`0xFFEE0000`、`0xFFEE1000`、
`0xFFEE2000`、`0xFFEE9000`、`0xFFEEB000`、`0xFFEEE000`、`0xFFEEF000`、
`0xFFEF6000`、`0xFFEFC000`（DDRC1 页浮空值随上电变化，不用 crc，
只看尺寸字 `0xFFEFD3F0`）。某页 crc 卡死即断电重上、跳过该页继续，
卡死本身在拆板前暴露，不浪费拆板轮次。

**阶段 B（拆板一轮，逐颗独立翻转+恢复）**：每颗翻转后上电，核开机行
（Board/Ver/Speed/Top of RAM/presents）、跑阶段 A 定版的整页指纹套件
（稳定页 crc、易变页 dump 由我按易变词掩码 diff、DDRC1 尺寸字）；
任一页指纹变化时立即在翻转状态下 dump 该页贴回，我逐字 diff 定 exact
变化位。开机到不了提示符即记为该电阻效应（启动阻断），恢复该颗继续下一颗。
全部测完恢复原位后重跑套件，应与基线指纹一致作收尾核验。

口径说明：本轮「确定」范围为可读 SoC MMIO 寄存器宇宙（已验稳的页）；
外挂芯片内部状态不在寄存器口径内，不再为此要求重拆板。


**阶段 A 结果（2026-12-27，用户实测）**：9 页全部能完整读完无卡死。
稳定页（双跑一致，基线指纹）：`0xFFEE1000`=4c817809、
`0xFFEE2000`=4bf4a992、`0xFFEE9000`=5b7f50b6（strap 页）、
`0xFFEEE000`=7a04cff5。
易变页（双跑不一致）：`0xFFEE0000`（51b5252a/4cb5d17a，含计时器
`00F8`）、`0xFFEEB000`（73f7acd0/17f1abcd）、`0xFFEEF000`
（c66a86ec/d7d33460）、`0xFFEF6000`（28418868/1132f10f）、
`0xFFEFC000` DDRC0（7793fa42/6343f14c）。
DDRC1 尺寸字 `0xFFEFD3F0` 基线读 `88148981`，属浮空图案族
（先前见 `a8148c81`/`a8148f89`），随上电变化，故只看是否有确定值、
不比对字面量。


**阶段 A2 结果（2026-12-27，用户实测双 dump）**：
`0xFFEE0000` 页双 dump 逐字比对，仅 `0xFFEE00F8` 一字不同
（15df2a02→170d76c8，计时器，与代码定位吻合），其余 1023 字全同。
DDRC0 页（`0xFFEFC000`）双 dump 仅 6 字不同：
`0xFFEFC010`（00000033→00000031）、`0xFFEFC5EC`（00802426→00262426）、
`0xFFEFC628`（19→1a）、`0xFFEFC660`（0f→0e）、
`0xFFEFC66C`（00402727→00202727）、`0xFFEFC6AC`（00202527→00302527）——
后五者均落在 `0xC5C0–0xC6B0` 校准结果块内，属尾随/抖动字。
定向双读的 `0xFFEEB400/0xFFEEB600`、`0xFFEEF000/0xFFEEF400`、
`0xFFEF6000/6440/6688/680C` 两读全同，暂定稳定。
保留条款：人工逐字比对若有遗漏，阶段 B 收尾的基线复测会暴露
（恢复态与基线不一致即改判易变字），不影响一轮拆板结论。
