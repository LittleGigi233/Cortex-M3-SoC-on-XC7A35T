# ARM Cortex-M3 SoC 的 FPGA 实现

## 基于 EGO1（XC7A35T）的移植、外设驱动与 UART Bootloader

**实验报告**

- 实验题目：ARM Cortex-M3 SoC 的 FPGA 实现
- 组员：____________________　学号：____________________
- 课程：____________________　指导教师：____________________
- 日期：2026 年 12 月

> 原始开源项目：whik，`cortex_m3_on_xc7a100t`
> GitHub：https://github.com/whik/cortex_m3_on_xc7a100t.git
>
> 本报告以上游 Cortex-M3/GPIO/UART 示例为起点，完成的是在实物 EGO1 V2.2 上的器件与引脚移植、
> 裸机应用重构、八灯流水、ITCM UART Bootloader、PC 自动上传工具和第二个游戏应用。上游原始
> README、Keil 工程与许可证保留在项目中，详见第 1.2 节和参考文献。

## 摘要

本实验在 EGO1 V2.2 开发板的 Artix-7 `XC7A35T-1CSG324C` 上实现了一个包含 ARM DesignStart
Cortex-M3 软核、AXI GPIO、AXI UART Lite 的片上系统。硬件部分完成了器件迁移、Clocking Wizard
时钟配置、GPIO 位宽扩展、AXI 地址分配、引脚约束与综合实现；软件部分使用 Arm GNU GCC 编写了
不依赖操作系统的裸机 C，完成启动文件、链接脚本、SysTick 时基、GPIO/UART 轮询驱动和八灯流水。

在完成题目要求的基础上，本组进一步把“修改 C 后必须重新综合 FPGA”改进为串口更新应用：在 ITCM
起始 16 KiB 放置常驻 UART Bootloader，把应用重定位到 `0x00004000`，通过 COM3 发送带长度和
CRC-32 的二进制，校验后写入 ITCM、设置 VTOR 和 MSP 并跳转。最终实现了 Python/BAT 一键编译上传、
一个完全通过串口交互的猜数字应用，并完成了 RTL 仿真、时序分析、真实烧录与上传验证。

最终 40 MHz 设计的布线后资源为 11,042 LUT、4,070 寄存器、32 BRAM、3 DSP；建立时间
WNS = +0.933 ns、保持时间 WHS = +0.052 ns，TNS = THS = 0，无失败端点，全部时序约束满足。
真实板卡完成了 bitstream 下载、八灯流水验证、Bootloader 实机上传和串口游戏交互。

**关键词：** ARM Cortex-M3；EGO1；XC7A35T；AXI GPIO；AXI UART；ITCM Bootloader；静态时序

## 1. 实验背景、题目与来源说明

### 1.1 实验题目与目标

课题要求是“ARM Cortex-M3 SoC 的 FPGA 实现”：在 FPGA 上搭建包含 M3 核、GPIO、UART 的 SoC，
编写程序控制 GPIO 实现 LED 闪烁，并通过 UART 串口输出 `Hello World`。这是一个软硬件协同实验：
硬件上要正确集成处理器、总线和外设；软件上要让编译器产出的 ARM 指令真正在软核上运行，并驱动外设。

本组的具体目标：

1. 把上游面向 `XC7A100T` 的原始工程迁移到实验发放的 EGO1 V2.2（`XC7A35T`）。
2. 实现可综合、可布线、时序收敛的 Cortex-M3 + GPIO + UART SoC。
3. 用裸机 C 驱动 GPIO 和 UART，完成八灯 one-hot 流水与串口问候、状态报告。
4. 分析并解决空壳综合、时钟时序、器件/引脚不一致等工程问题。
5. 增加常驻 UART Bootloader 与自动上传，使后续只改 C 时不必重新综合。
6. 用 Vivado STA、XSim RTL 仿真和实物 UART 数据形成可复查的验证链。

### 1.2 原始项目与本组工作的区分

原始开源项目为 whik 的 `cortex_m3_on_xc7a100t`，教程介绍用 ARM DesignStart Cortex-M3 软核在
Artix-7 上创建 SoC，添加 GPIO 和 UART，并用原始 Keil MDK 示例控制 LED、输出 `Hello World`。
项目地址：**https://github.com/whik/cortex_m3_on_xc7a100t.git**。原始 `README.md`、`mdk_prj/`、
`LICENSE` 保留未冒充为本组原创。

本组完成和修改的主要内容包括：

- 核实实物为 EGO1 V2.2 而非旧手册所述板级版本，完成 `xc7a35tcsg324-1` 重定向和引脚重约束；
- 把 AXI GPIO 通道1扩为 8 位输出，完成 V2.2 的八灯映射与新时钟配置；
- 用 GCC 重新编写裸机启动、链接、时钟节拍、UART/GPIO 驱动及八灯流水，不再依赖 Keil/J-Link；
- 设计并实现 ITCM 常驻 Bootloader、重定位应用、CRC-32 上传协议、汇编跳转桥与 PC 上传器；
- 实现自动扫描/编译多个 C 的一键工具，并新增纯串口交互的猜数字应用作为可扩展性验证；
- 完成 RTL 功能仿真、最终资源/时序报告与真实 EGO1 的下载、上传和串口测试。

## 2. 实验环境

| 类别 | 实物/版本 |
|---|---|
| 开发板 | 红色 EGO1 V2.2，板面丝印 ES-328-V2.2 |
| FPGA | AMD/Xilinx Artix-7 XC7A35T-1CSG324C |
| 主时钟 | 板载 100 MHz 有源晶振，引脚 P17 |
| 下载与串口 | 单个 microUSB J6，经板载 FTDI 双通道：A 为 JTAG，B 为虚拟串口 COM3 |
| JTAG 目标 | `xc7a35t_0`，FTDI 序列号 1234-TUL |
| FPGA 工具 | Vivado 2018.3（综合、实现、XSim、Hardware Manager/`hw_server`） |
| 软件工具链 | 项目自带 xPack Arm GNU GCC 13.2.1，`arm-none-eabi-gcc` / `objcopy` / `objdump` |
| 主机脚本 | Python 3（标准库）、Windows PowerShell SerialPort/.NET；Windows |
| 调试条件 | 板卡上电，JP2 三针跳线在 JTAG 侧；串口 115200、8 数据位、无校验、1 停止位 |

实验中发现实际板卡与随附旧手册并不完全一致：实物 V2.2 使用单 USB 复合 FTDI 桥，LED 网络和
引脚也与旧版不同，因此以实物丝印、V2.2 原理图/Vivado 枚举结果为准。Vivado 只把 `.bit` 下载到
FPGA SRAM，断电丢失；未把 MCS 烧写到板载 QSPI Flash。

## 3. 硬件设计与实现

### 3.1 SoC 总体结构

```text
        EGO1 100 MHz 晶振 (P17)
                  │
                  ▼
           Clocking Wizard / MMCM
                  │ 40 MHz (25 ns)
                  ▼
        ┌─────────────────────────┐
        │ ARM DesignStart Cortex-M3│
        │                         │
        │  ITCM 64 KiB   DTCM64KiB│
        └───────────┬─────────────┘
                    │ AHB/AXI 接口
                    ▼
            AXI Interconnect
             ┌──────┴───────┐
             ▼              ▼
       AXI GPIO         AXI UART Lite
     ch1 8位→LEDs       115200 8N1
     ch2 4位←Keys         │
             │             ▼
          D2_0…D2_7    FTDI通道B→COM3

   独立 JTAG 通道A：下载 bitstream / 硬件调试
```

图 1　SoC 硬件结构框图

CPU 是 ARM DesignStart 提供的可综合 Cortex-M3 软核，而不是特定芯片内的硬核；综合后占用
FPGA 的 LUT、FF、BRAM 和 DSP。处理器本地有 64 KiB ITCM 和 64 KiB DTCM，分别用于指令/只读数据
和读写数据/栈。AXI Interconnect 将 CPU 的 AXI 事务分配到内存映射的 GPIO 和 UART 外设。

### 3.2 时钟、复位与器件约束

原工程输入时钟和器件与实物不一致。本组将目标器件改为 `xc7a35tcsg324-1`，核实 EGO1 的
100 MHz 时钟在 P17，并修正原约束中重复/不符合实际的时钟定义。Clocking Wizard 用芯片内 MMCM
从 100 MHz 生成 40 MHz 核时钟，馈给 CPU、AXI 互连、GPIO 和 UART，使整个 SoC 同源同步工作。
主时钟约束周期为 **25.000 ns**。复位输入 P15 为低有效。

最初尝试 50 MHz 时，布线后 Setup WNS 为 −0.485 ns、TNS −8.333 ns、有失败端点；即使进行
较激进的 phys_opt 也只改善到约 +0.026 ns。因此正式设计采用 40 MHz，最终得到正的建立与保持
裕量。这个选择不是降低功能，而是按时序签核结果留出可靠余量。

最终使用的引脚（EGO1 V2.2）如下：

| 功能 | 引脚/电平说明 |
|---|---|
| 100 MHz 时钟 / 低有效复位 | P17 / P15 |
| LED D2_0、D2_1、D2_2、D2_3 | K2、J2、J3、H4；输出 1 点亮 |
| LED D2_4、D2_5、D2_6、D2_7 | J4、G3、G4、F6；输出 1 点亮 |
| 按键 S0、S1、S2、S3 | R11、R17、R15、V1；按下为高 |
| AXI UART TXD / RXD | T4 / N5 |

软件位映射为 `led[7]` 对应 D2_0，…，`led[0]` 对应 D2_7；所以初值 `0x80` 点亮 D2_0，
随后逻辑右移即可依次点亮 D2_1→…→D2_7。I/O Bank 按 EGO1 供电使用 LVCMOS33。

### 3.3 AXI GPIO

GPIO 使用 AXI GPIO IP，基址 `0x4000_0000`。实验将通道1的输出宽度改为 **8 位**，把原先只够驱动
较少灯的输出扩展到 EGO1 一排八颗绿色 LED；通道2保持 **4 位输入**，读取四个独立按键。

- 通道1数据寄存器：写 `0x4000_0000 + 0x00`，软件位模式直接输出到 LED。
- 通道2数据寄存器：读 `0x4000_0000 + 0x08`，低四位为 S0..S3 状态。

GPIO 的核心作用是让处理器用普通的存储器写/读指令控制外部引脚。软件向通道1写 one-hot 码，
硬件 AXI 事务经互连落到 GPIO 寄存器，再由约束后的 IOB 显示到 LED；按键状态则经输入缓冲读回 CPU。
最终八个 I/O 均实际接入，硬件验证中可看到逐位流动。

### 3.4 AXI UART Lite

UART 基址 `0x4060_0000`，通过 AXI UART Lite 实现，波特率 **115200 bit/s，8N1，无流控**。
寄存器偏移：接收数据 +0、发送数据 +4、状态 +8。发送数据驱动 EGO1 的 UART TXD（T4），接收数据
从 RXD（N5）进入；在 PC 端对应 FTDI 通道B枚举的 **COM3**。通道A同一物理 USB 口提供 JTAG，
两个通道可同时工作。

裸机驱动采用轮询：写 TX 前检查状态中的 TX FIFO 满位，收到字符时检查 RX FIFO 有效位并读取数据。
没有使用库函数 `printf`，所有字符串和数字输出都由自己的 UART 驱动完成。对 40 MHz、115200 baud，
每个字符约 86.8 µs；这使真实串口抓包和上板交互的时延可以解释。

### 3.5 综合、实现与硬件配置流程

Vivado 工程目标为 `xc7a35tcsg324-1`，Block Design 使用全局综合（关闭曾导致旧检查点空壳的
OOC 模式）。工程保留原生 ARM Cortex-M3 参数、AXI/UART IP，并启用 ITCM 初始化，将
`sim/itcm_init.hex` 的每行 32 位字写入 ITCM BRAM。综合后实现包含布局、布线、时序分析和 bitstream。

调试板卡时，Vivado 最初只能看到 FTDI 目标的 `(0)`，没有 FPGA。原因不是驱动或工程，而是
三针跳线 JP2 位于 QSPI 启动侧；把它改到 JTAG 侧后，Hardware Manager 枚举到 `xc7a35t_0`，
下载时得到 `End of startup status: HIGH`。这属于硬件实验环境的必要排查，最终 `.bit` 成功对 FPGA
SRAM 配置，而不是写 QSPI。

## 4. 软件设计与实现

### 4.1 裸机启动与链接

应用不再沿用上游 Keil 预编译固件，而是用 GCC 编译、链接。`startup.S` 在 ITCM 开头放 ARM 向量表，
Reset_Handler 复制 `.data`、清零 `.bss`、设置栈顶 `0x20010000`，最后开启中断并调用 C `main`。
链接脚本 `linker_app.ld` 将应用代码放 ITCM `0x00004000` 起 48 KiB，数据与栈在 DTCM。
编译参数包括 `-mcpu=cortex-m3 -mthumb -Os -ffreestanding -nostdlib`，不依赖 C 库或操作系统。

### 4.2 GPIO/UART 固件与八灯流水

主应用 `firmware/main.c` 的功能：

1. 初始化 GPIO 输出为 `0x80`，打开 AXI UART，先打印 `Hello World`。
2. 用 SysTick 定时器产生 1 ms 节拍；延时函数在等待期间执行 `WFI`，减少空转开销。
3. 每 200 ms 把 one-hot 模式右移一位：`10000000→01000000→…→00000001`，八步后回到 D2_0。
4. 每轮流水结束读取按键状态，并在串口输出：
   `EGO1 Cortex-M3 SoC | LED flow = D2_0 -> D2_7 | key state = xxxx`。
5. 循环往复，UART 打印穿插在步与步之间，不改变 LED 的时序顺序。

该流程同时调动了 CPU 指令执行、ITCM 取指、AXI GPIO 写、AXI UART 写、异常/中断（SysTick）和
普通 C 运行环境，是“Cortex-M3 SoC 跑起来”最直接的软件证明。

### 4.3 常驻 UART Bootloader

#### 4.3.1 目标与内存布局

常规流程改一行 C 也要重新综合/布线/生成 bitstream。观察到一个应用只有几百字节，完全可以放在
本地 ITCM，因此设计为“FPGA bitstream 固化 Bootloader 和默认应用，后续应用由 UART 更新”。

| 存储/区域 | 起始与长度 | 说明 |
|---|---|---|
| Bootloader | `0x00000000`，预留16 KiB | 实际 `.text` 976 字节 |
| 应用 | `0x00004000`，最多48 KiB | 默认流水428字节；最终游戏4336字节 |
| DTCM | `0x20000000`，64 KiB | 栈、`.data/.bss` |

应用换成新的链接脚本 `linker_app.ld`，所有绝对地址、向量表、复位入口均重定位到 `0x4000`。
Bootloader 自己链接在 0 起 16 KiB，因此上传覆盖上方应用时不会擦掉自身。

#### 4.3.2 启动、协议与校验

Bootloader 上电初始化 SysTick 1 ms 和 UART，输出：

```text
[BOOT] EGO1 Cortex-M3 UART bootloader v1.0
[BOOT] Send U within 2 s to upload; otherwise run the stored app.
```

它在约 2 s 窗口内等待 PC 的 ASCII `U`；窗口结束则检查 `0x4000` 处的初始 MSP 和 Reset 向量合法后
直接运行应用。收到 `U` 后发 ACK，进入小端二进制协议：

| 方向 | 内容 | 含义 |
|---|---|---|
| PC→M3 | `"BOOT"` + uint32 长度 + uint32 CRC32 | 12字节文件头；长度8..49152 |
| M3→PC | `0x06` ACK 或 `0x15` NAK | 头合法后请PC发原始 `.bin` |
| PC→M3 | 原始应用二进制（非 Intel HEX） | 按地址 `0x4000` 链接的 `.bin` |
| M3→PC | ACK/NAK | CRC、长度、向量表都通过后跳到新应用 |

CRC 使用标准 IEEE CRC-32（反射多项式 `0xEDB88320`）。Bootloader 逐字节更新 CRC，把4字节拼成
32位字写入 ITCM；成功后关闭自己的 SysTick，清除可能的异常状态，汇编桥设置：

```text
SCB->VTOR = 0x00004000
DSB; ISB
MSP = *(uint32_t *)0x00004000
PC  = *(uint32_t *)0x00004004    // Thumb 复位向量
```

随后应用的 `startup.S` 重新初始化自己的 `.data/.bss` 和栈。失败时 Bootloader 回 NAK 并停止，
避免跳入不完整代码。应用位于 FPGA 的 ITCM RAM：按 RST 逻辑复位后 Bootloader 仍在，超时会再次
进入已上传应用；掉电或重配置后 ITCM 恢复为 bitstream 内的默认八灯应用，需要重新上传。

#### 4.3.3 主机上传与一键工具

PC 端首先实现 `scripts/upload_app.ps1`：打开 COM3，等待 `[BOOT]`，发 `U`、12字节头、载荷，
计算 CRC 并等待 ACK/NAK。此后增加 `build_and_upload.py` 和双击入口 `一键编译上传.bat`：

- 自动扫描 `firmware/*.c` 并编号，排除系统 `bootloader.c`；本次显示 `[1] main.c`、`[2] guess_game.c`。
- 选中后用随项目携带的 Arm GCC 编译、链接、生成 `.bin`、计算 CRC；
- 启动/复用后台 `hw_server`，通过 JTAG 重新加载已经生成好的 Bootloader `.bit`，使 FPGA 重配置、
  CPU 回到 Bootloader；这一步没有重新综合或生成 bitstream；
- 通过已验证的串口上传器完成下载，并显示应用 UART 输出；若串口被占用，会在 JTAG 重启前报错停止。

这样操作者只改 C 并双击脚本、输入编号即可。若不愿自动重载 bitstream，可用 `--manual-reset`，
改为短按 S6 进入 Bootloader。

### 4.4 第二个应用：纯 UART 猜数字游戏

为验证 Bootloader 能安装不同应用及多 C 编译选择，将一段 Python 猜数字程序移植为
`firmware/guess_game.c`。它不使用 `input/printf/scanf/msvcrt`，只用前述 AXI UART 寄存器：

- 7 次机会；非数字如 `abc` 打印“请输入数字”，不加入记录也不扣次数；
- 初始答案 π 常量 `3.1415926941148647`，普通比较允许 `1e-12` 容差便于输入显示值；
- 若前四次有效数字为 `114, 514, 78, 91`，第五次数触发彩蛋并使最终答案等于该数；
- 手写十进制解析支持符号、小数、指数；Cortex-M3 无 FPU，使用链接进镜像的 libgcc.a 软件双精度；
- 有回显、退格、CR/LF/CRLF 行结束。针对不发换行的网页串口工具，还使用 SysTick 实现约
  **500 ms 字符间空闲超时自动提交**；这不是芯片传播延时，而是串口分帧策略；
- 输入 `R/r` 复位整局：`counts=7`、清空 history、answer 和答案文本恢复原π；彩蛋赢得42.7后
  再重开仍能恢复π；胜负后输入R也可重新开始。

最终游戏镜像 **4336 字节，CRC-32 `0x2D909E92`**，经一键脚本真实上传后逐项交互通过，证明该
SoC 不仅能运行固定演示，也有足够软件扩展能力。

### 4.5 复现方法

在本项目根目录双击 `一键编译上传.bat`，按编号选择：

```text
[1] main.c        → 编译上传八灯流水默认应用
[2] guess_game.c  → 编译上传纯UART猜数字游戏
```

上传前关闭占用 COM3 的串口助手/网页；待窗口出现 `Upload OK`、`[全部完成]` 后再打开串口。
命令行等价入口为 `python build_and_upload.py`，也可 `--source 文件名`、`--manual-reset`、`--no-upload`。

## 5. 实验过程、问题与解决

硬件与软件并非一次成功，主要排查记录如下：

1. **板卡识别错误假设**：随附旧手册为 V1.2，但实物 V2.2 丝印 ES-328-V2.2，使用单个 FTDI
   复合 USB 桥。重新按 V2.2 原理图确定 LED、按键、UART、复位引脚，避免套用旧板网络。
2. **Vivado 不识别 FPGA**：仅见 FTDI `(0)`。将 JP2 从 QSPI 侧改到 JTAG 侧，枚举
   `xc7a35t_0` 后下载成功，`End of startup status: HIGH`。
3. **综合空壳/0 LUT**：OOC 检查点与 Block Design 全局综合模式不一致导致 IP 黑盒；改
   `SYNTH_CHECKPOINT_MODE=None`、清缓存并全局综合，资源恢复为完整 CPU+外设。
4. **50 MHz 时序不过关**：WNS −0.485 ns，40 个失败端点；改 40 MHz 后 +0.933 ns，满足并保留余量。
5. **Bootloader 的验证顺序**：先 RTL 仿真 Bootloader 超时跳转并运行八灯，再用136字节独立演示
   程序验证 UART 上传/CRC/写入/跳转，再烧真 bit。真板分别实际上传了演示程序和正式428字节应用，
   随后又完成最终4336字节游戏上传；因此不是“只编译未上板”。
6. **COM3 被占用**：一键脚本原本先编译、随后自动重启；串口助手占用 COM 时上传器先失败而重启仍继续，
   结果 Bootloader 超时回到默认应用，看起来像“编译 guess 却还是 main”。加固为启动上传器后检测
   进程是否已退出，打不开串口就在 JTAG 重启前报错停止，并提醒先关闭串口助手。
7. **网页工具发送无换行**：CoderTools 默认“行结束符=无”，只收到 `456` 的回显，不会提交整行。
   一方面指导选择 CR+LF，另一方面固件增加 SysTick 500 ms 空闲自动提交，真实只发 `456` 即可在大约
   半秒后收到“大了”。并加入 `R/r` 复位状态，经真板验证。

## 6. 实验结果与分析

### 6.1 Vivado 资源与时序

最终设计为 40 MHz、全局综合、成功布线并生成 bitstream。资源如下：

| 资源 | 综合报告 | 布线后 | 器件可用量 | 布线后利用率 |
|---|---:|---:|---:|---:|
| Slice LUT | 11,343 | 11,042 | 20,800 | 53.09% |
| Slice Register/FF | 4,320 | 4,070 | 41,600 | 9.78% |
| Block RAM Tile | 32 | 32 | 50 | 64.00% |
| DSP48 | 3 | 3 | 90 | 3.33% |
| 外部 IOB | 18 | 18 | 210 | 8.57% |
| MMCM | 1 | 1 | — | — |

表 1　最终资源使用

最终实现日志：**113 Infos、54 Warnings、0 Critical Warnings、0 Errors**，`write_bitstream completed successfully`。

| 时序检查 | 结果 |
|---|---:|
| 主时钟周期 | 25.000 ns（40 MHz） |
| Worst Setup Slack（WNS） | **+0.933 ns** |
| Total Negative Slack（TNS） | 0.000 ns |
| 失败 setup 端点数 | 0 / 9689 |
| Worst Hold Slack（WHS） | **+0.052 ns** |
| Total Hold Slack（THS） | 0.000 ns |
| 失败 hold 端点数 | 0 |
| 结论 | All user specified timing constraints are met. |

表 2　最终布线后时序

最差 setup 路径位于 Cortex-M3 核内地址计算相关寄存器到控制状态寄存器，数据路径总延时
**23.796 ns**，其中逻辑 5.329 ns（22.394%）、布线 18.467 ns（77.606%），逻辑级数30，
余量 +0.933 ns。该数据表明：虽然 25 ns 周期下数据路径约 23.8 ns，但两者不是同一个量；
slack 已扣除时钟到达、建立时间、偏斜等要求。WNS/WHS 是时序裕量，不能当成传播延时/污染延时。
余量较小（尤其 hold 的52 ps）说明改 RTL、约束或实现策略后必须重新分析时序，不能认为一次通过永远通过。

### 6.2 RTL 功能仿真

XSim testbench 对 100 MHz 输入经 MMCM 输出40 MHz 的真实 RTL 进行仿真，按115200波特率真实位宽
逐字节采样 UART TX。为控制仿真时间，用编译宏把实际2秒 Bootloader超时缩成2 ms、把200 ms流水步进
缩成1 ms、1 ms流水步进并静默启动日志；协议、跳转、应用代码相同，小宏只改变时间常数。

| 仿真用例 | 实际结果 |
|---|---|
| Bootloader 超时→默认应用 | 约2.009 ms从0进入0x4000应用；八灯依次80→40→20→10→08→04→02→01；`TEST_PASS` |
| UART上传136字节演示（CRC `0xF28B7252`） | 三阶段ACK成功；输入ITCM后跳到上传程序；UART输出`UPLOAD DEMO OK`，LED=10101010；`TEST_PASS` |
| 默认应用 UART 文本 | `Hello World\r\n` 等逐字节正确；流水八步验证通过 |

表 3　XSim RTL 验证

仿真日志：`verification/sim_bootloader_fallback.log`、`verification/sim_bootloader_upload.log`。
仿真是功能闭环：不仅看到了 ACK，还看到了上传后 demo 在 M3 上实际输出字符串和写 GPIO，排除了
“上传成功但跳到了旧程序”的假象。

### 6.3 真实硬件烧录、串口与一键流程

1. **bitstream 烧录**：Vivado Hardware Manager 检测 `xc7a35t_0`，PROGRAM 完成，End of startup HIGH。
   新 Bootloader bitstream 文件 `flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit`，1,052,329字节。
2. **默认启动**：Bootloader超时后默认应用真实COM3输出 `Hello World` 与
   `EGO1 Cortex-M3 SoC | LED flow = D2_0 -> D2_7 | key state = 0000`。
3. **真实上传测试**：先经 COM3 上传136字节演示程序，收到 `Upload OK` 后真实 UART 输出
   `UPLOAD DEMO OK`；再上传正式428字节应用（CRC `0x5F3D1BCD`）收到 `Hello World`，
   随后7秒实时抓包得到四组八灯状态报告。证明 Bootloader 在实物 XC7A35T 的 ITCM 中改写了应用并执行。
4. **一键脚本实测**：真实运行 `一键编译上传.bat`，自动GCC编译、重载现成bitstream、上传；
   控制台打印428字节编译结果与 `Upload OK`。脚本对串口占用先报错，并保留后台 `hw_server`
   稳定 COM3 的 VCP/D2XX 状态。
5. **最终游戏实测**：上传4336字节版（CRC `0x2D909E92`）。无换行只发 `456`，约0.8秒时已收到回显、
   “大了”和新提示；前四次114/514/78/91后第五次42.7得到“答对了/答案是42.7”；发送小写r重开，
   再输入π显示值可答对且答案恢复π；重开首猜42.7只显示“大了”说明彩蛋history已清；
   重开后连续7个0耗尽次数，发送R又恢复7次。测试完成后发送R，板卡停在全新一局“请猜一个数:”。

表 4　实物验证摘要（详细原始记录见 `verification/hardware_verification.txt` 与 `verification/guess_game_hardware_test.txt`）

### 6.4 结果讨论

从系统角度看，本实验覆盖了软核 SoC 的主要环节：时钟与复位、总线互连、存储器映射 I/O、外设驱动、
C 运行时环境、时序收敛与板级调试。GPIO/UART 是题目硬件要求，裸机 C 是软件要求，两者在真板上
共同工作后才证明“ARM Cortex-M3 SoC 的 FPGA 实现”成立。Bootloader 把同一硬件扩展为可在线更新
应用的平台，仍以 ITCM/CPU 复位向量为核心，没有更换 SoC 结构或重新综合来适配每个 C 程序。

资源上 Block RAM 利用率64%较突出，原因主要是 Cortex-M3 的 ITCM/DTCM 初始化存储器与相关逻辑；
LUT 使用约53%，寄存器约9.8%，设计未超出器件。布线路径占数据延时77.6%，说明 FPGA 上长互连对
最高频率影响明显，也解释了为什么新增逻辑或更改布局后必须重做STA。

验证层次上，RTL 保证逻辑/协议，静态时序保证在PVT模型下满足时序，真实板卡保证引脚、电压、下载、
USB桥、UART终端与物理交互；三者不能相互替代。本实验三类证据均保留在 `verification/`：
`vivado_build.log`、`timing_summary_routed.rpt`、`sim_bootloader_*.log`、
`hardware_bootloader_*.log`、`guess_game_*.txt`。最终校验和见 `verification/SHA256SUMS.txt`。

## 7. 结论、不足与改进方向

### 7.1 结论

1. 成功在 EGO1 V2.2 XC7A35T 上实现含 Cortex-M3、8位LED GPIO、4位按键GPIO、UART的 SoC，
   裸机 C 可在实物运行并完成八灯流水、串口问候与状态输出。
2. 在 ITCM 中实现了可重复使用的 UART Bootloader，应用重定位到0x4000并由 CRC/长度/向量校验
   保护；真机上传不同应用并执行，验证了“改C只编译上传”的可行性。
3. 自动化脚本和纯UART游戏展示了系统的可复现性与扩展性；最终40 MHz WNS +0.933 ns、
   WHS +0.052 ns，全部约束满足，功能、资源和时序验证均完成。

### 7.2 不足与改进

- 上传应用存于易失 ITCM，FPGA 掉电需重新加载 Bootloader bitstream 并运行/上传应用；可进一步为板载
  QSPI Flash 编写Boot驱动，实现掉电保存。
- 上传协议无签名/加密，CRC只检查偶然数据错误；如用于正式固件升级应增加哈希/数字签名、版本和回滚。
- 当前应用区直接覆盖，不是 A/B 双分区；理想方案先写暂存区、校验成功后再切换，保留旧应用可回滚。
- 外设主要采用轮询；可加入 UART 中断/FIFO DMA、降低大流量接收丢失风险并降低 CPU 占用。
- 仅对当前应用和默认 bitstream 做了实物验证；可自动生成更多测试激励、扩展BIST和覆盖率。

## 参考文献

[1] whik. “cortex_m3_on_xc7a100t”：如何用 FPGA 实现一个 ARM Cortex-M3 软核（原始开源项目）.
GitHub. **https://github.com/whik/cortex_m3_on_xc7a100t.git**（原始 `README.md`、`LICENSE`、`mdk_prj` 随工程保留）.

[2] Arm. “DesignStart Cortex-M3 Processor / Cortex-M3 Technical Reference Manual”：软核集成、ITCM/DTCM、
矢量表与异常模型。

[3] Xilinx. “AXI GPIO v2.0 Product Guide (PG144)”、“AXI UART Lite v2.0 Product Guide (PG142)”、
“Vivado Design Suite User Guide: Design Analysis and Closure Techniques (UG906)”：外设寄存器与实现时序报告。

[4] 本工程：`README_EGO1.md`（移植与使用）、`BOOTLOADER.md`（协议与验证）、
`firmware/`（裸机源码）、`verification/`（原始日志）。

## 附录 A　主要文件清单

| 内容 | 文件/位置 |
|---|---|
| 顶层 RTL / 约束 | `rtl/top_hdl.v`、`xdc/top_hdl.xdc` |
| Cortex-M3 Block Design 与脚本 | `vivado_prj/`、`bd/cm3_core/`、`scripts/ego1_*.tcl` |
| 最终 bitstream / MCS | `flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit` / `.mcs` |
| 裸机启动与链接 | `firmware/startup.S`、`linker_app.ld`、`linker_boot.ld` |
| 流水与Bootloader | `firmware/main.c`、`firmware/bootloader.c`、`firmware/boot_jump.S` |
| 游戏/PC工具 | `firmware/guess_game.c`、`build_and_upload.py`、`一键编译上传.bat`、`scripts/upload_app.ps1` |
| 报告验证证据 | `verification/hardware_verification.txt`、`timing_summary_routed.rpt`、`guess_game_hardware_test.txt` 等 |

## 附录 B　最终 bitstream 校验信息

- 文件：`flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit`
- 大小：1,052,329 字节
- SHA-256：`A8E76E32A790F4E1643FCE3304C74A9DE3EF2344E0FA4434233AA21D22280B86`
- 目标器件：`7a35tcsg324`；Vivado 2018.3 生成于 2026-12-21 20:00:31
- 最终实现报告：Setup WNS +0.933 ns、Hold WHS +0.052 ns、0 Critical Warnings、0 Errors
