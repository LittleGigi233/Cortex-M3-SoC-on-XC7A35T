# EGO1 Cortex-M3 SoC 移植与使用说明

本目录是原始 `cortex_m3_on_xc7a100t` 工程在 **EGO1（XC7A35T-1CSG324C）** 上的移植版本。
原始教程 [README.md](README.md) 与 [mdk_prj](mdk_prj) 保留作参考；实际交付以本说明、[firmware](firmware)、
[xdc/top_hdl.xdc](xdc/top_hdl.xdc) 和 `flash/` 下的 EGO1 构建产物为准。

## 已实现的功能

- ARM DesignStart Cortex-M3 软核，64 KiB ITCM + 64 KiB DTCM。
- 2 个主端口的 AXI Interconnect，连接 AXI GPIO 与 AXI UART Lite。
- GPIO 通道 1 扩为 **8 位输出**，接 EGO1 V2.2 的一排八个绿色 LED（原理图网络名 D2_0–D2_7）。
- GPIO 通道 2 的 4 位输入接 S0–S3 按键（默认为低，按下为高）。
- AXI UART Lite 接板载 FTDI 的 UART 通道，115200 baud、8N1；本机枚举为 COM3。
- **八灯流水**：每次只点亮一颗 LED，按 `D2_0 → D2_1 → … → D2_7` 顺序移位，每步保持
  200 ms，走完一轮约 1.6 s 后从 D2_0 重新开始。
- UART 上电先输出 `Hello World`；每走完一轮流水再次输出 `Hello World` 和
  `LED flow = D2_0 -> D2_7`、四位按键状态。串口通信在流水循环之外，不会改变每步的 LED 图案。
- **常驻 UART Bootloader + 默认八灯应用**：Vivado 把 Bootloader 固化在 ITCM 起始 16 KiB，
  默认应用链接在 `0x00004000`。复位后 Bootloader 等待约 2 s：收到串口 `U` 就接收并校验新应用、
  写入 ITCM 后跳转；超时则直接运行当前应用。详见 [BOOTLOADER.md](BOOTLOADER.md)。
- 以后只改 C 时，用 Arm GCC 重新编译并通过现有 COM3 上传 `ego1_app.bin` 即可，**不需要重新综合或烧
  新 FPGA bitstream**。上传的应用存于 ITCM RAM，掉电后 FPGA 配置和上传内容都会丢失；重新用 JTAG 下载
  已生成的 Bootloader bitstream（无需综合）后，Bootloader 超时会启动内置默认八灯应用，也可再次上传新应用。
  新的 Bootloader bitstream 和 COM3 上传链路均已在实物 EGO1 上验证通过（见下文）。
- **一键入口**：改 `firmware` 下的应用 C 后双击 [一键编译上传.bat](一键编译上传.bat)，脚本自动列出
  `[1] main.c`、`[2] guess_game.c` 等文件，输入序号即可自动编译、CRC 校验、重启 Bootloader 并经 COM3 上传；
  也可运行 `python build_and_upload.py` 或 `--source 文件名`。
  ARM GCC 已随项目放在 `.tools/arm-gnu/`，不需要手配环境变量。详细选项见 [BOOTLOADER.md](BOOTLOADER.md)。
  **点脚本前先关闭串口助手**；上传成功后，再以 115200 8N1 打开 COM3。游戏支持 CR/LF 立即提交，也支持发送后停约0.5秒自动提交，所以网页“行结束符=无”也能直接用。
- **第二个应用 [firmware/guess_game.c](firmware/guess_game.c)**：把用户给的 Python 猜数字游戏改成
  裸机 C/UART 版。7 次机会；小数/负数/指数解析、回显、退格、大了/小了、答案是、按任意键结束全部经 COM3；
  前四次输入 `114,514,78,91` 后第五次触发彩蛋并让最终答案等于第五次数。猜数时或结束后发送 `R/r`
  可重新开始，次数、历史、答案全部恢复。一键菜单选 `[2]` 即可编译上传。

## EGO1 引脚与地址

| 功能 | FPGA 引脚 | 说明 |
|---|---|---|
| 系统时钟 | P17 | 板载 100 MHz 有源晶振 |
| 复位 | P15 | 专用 RST 按键，低有效 |
| LED D2_7 / D2_6 / D2_5 / D2_4 | F6 / G4 / G3 / J4 | V2.2 命名；输出高电平点亮 |
| LED D2_3 / D2_2 / D2_1 / D2_0 | H4 / J3 / J2 / K2 | 与上排合起来即 `led[7:0]` 对应的连续八灯 |
| 按键 S0–S3 | R11 / R17 / R15 / V1 | 按下输入高 |
| UART TX（FPGA 发） | T4 | 接板载 FTDI 的 UART_RX（UART_RX 网络名） |
| UART RX（FPGA 收） | N5 | 接板载 FTDI 的 UART_TX（UART_TX 网络名） |
| SWCLK | E15 | J5 第 17 脚；P 侧专用时钟输入 |
| SWDIO | E16 | J5 第 18 脚；双向 IOBUF |

注意：手册中的 UART_RX/UART_TX 是 USB-UART 桥一侧的网络名，FPGA 的发送/接收方向与其相反。
随机附带的 v1.2 PDF 描述的是早期双 USB 口、CP2102 的版本；实物板为 **ES-328-V2.2**，
采用单个 J6 `JTAG & UART` 口和 FTDI FT2232H 类双通道桥（Windows 描述 `TUL`，通道 A 为 JTAG，
通道 B 为 COM3）。两者 UART 的 FPGA 引脚均为 T4/N5。V2.2 的 LED 分组命名与旧手册不同，
但 F6/G4/G3/J4 仍然是四个绿色 LED。最终 8 灯版本按 V2.2 文档补齐了 D2_0–D2_3
（K2/J2/J3/H4）；`led[7]` 对应 D2_0，`led[0]` 对应 D2_7，因此 C 代码右移一位就按编号顺序流动。
原始工程中的 V13/V14（SRAM 复用脚）以及 V11/R12（SRAM 数据/地址脚）均不能用于 EGO1 的 UART/SWD。

| 外设 | 基地址 | 使用方式 |
|---|---|---|
| AXI GPIO | `0x4000_0000` | 通道 1 偏移 `0x00`：LED；通道 2 偏移 `0x08`：按键 |
| AXI UART Lite | `0x4060_0000` | RX `+0x00`、TX `+0x04`、STAT `+0x08`、CTRL `+0x0C` |
| ITCM | `0x0000_0000` | 64 KiB，存放程序；bitstream 包含初始化内容 |
| DTCM | `0x2000_0000` | 64 KiB，`.bss`、栈顶 `0x2001_0000` |

## 时钟方案

EGO1 在 P17 提供 100 MHz，原始 Clocking Wizard 却按 50 MHz 输入配置，且原 XDC 又添加了
重复的 `create_clock`，会导致 MMCM FVCO 超出范围、时钟约束被覆盖。

最终配置为：

- 输入：100 MHz，10 ns；
- MMCM：`DIVCLK_DIVIDE=1`，`CLKFBOUT_MULT_F=10`，VCO=1000 MHz；
- 输出：`CLKOUT0_DIVIDE_F=25`，CPU/AXI/UART HCLK=**40 MHz**。
- 删除顶层重复 `create_clock`，由 Clocking Wizard 生成的约束定义输入时钟。

为什么不用 50 MHz：在 xc7a35t-1 上，50 MHz 初版布线后 Setup WNS 为 **-0.485 ns**
（40 个失败端点，TNS -8.333 ns）。对布线后网表使用
`phys_opt_design -directive AggressiveExplore` 可以改善到 WNS **+0.026 ns**、TNS 0，
但裕量很小。因此正式固件和默认 bitstream 使用 40 MHz，以换取可靠时序余量；功能与
115200 波特率不变。固件中的 `CORE_CLOCK_HZ` 必须与 PLL 输出一致。

## 关键修复记录

1. 工程器件从原始的 `xc7a100tfgg484-1` 改为 `xc7a35tcsg324-1`。
2. 解锁并重新生成全部 IP，确认 Cortex-M3 IP 为 Rev.38，原外设与软核可用于 EGO1。
3. 将合成流程从残缺的 OOC（Hierarchical）改为全局 `SYNTH_CHECKPOINT_MODE=None`，
   避免旧缓存把 Cortex-M3 及所有外设当黑盒、综合出 0 LUT 的空壳。
4. 重写 EGO1 引脚约束与 IO 标准；UART 改到手册规定的 T4/N5；SWD 改到 J5 的 E15/E16。
5. 撤销遗留的 50 MHz 输入配置和重复时钟定义。
6. 用 Arm GNU GCC 13.2.1 重新编译一份独立的裸机固件，输出题面要求的字面量
   `Hello World`（原预编译固件只打印 `Hello DesignStart ... XC7A100T`）。
7. 将重新编译的固件转换成 ARM DesignStart ITCM 初始化格式并写入 IP 配置。

## 固件与重建

源码：

- [firmware/main.c](firmware/main.c)：GPIO、UART 轮询、SysTick 1 ms 时基、LED 闪烁与打印。
- [firmware/startup.S](firmware/startup.S)：Cortex-M3 向量表、栈、`.data/.bss` 初始化。
- [firmware/bootloader.c](firmware/bootloader.c)、[firmware/boot_jump.S](firmware/boot_jump.S)：常驻 UART Bootloader 与跳转桥。
- [firmware/linker_boot.ld](firmware/linker_boot.ld)、[firmware/linker_app.ld](firmware/linker_app.ld)：Bootloader（0x0000，16 KiB）／应用（0x4000，48 KiB）内存布局。
- `firmware/build/boot/`、`firmware/build/app/`：GCC 产出的 Bootloader 与应用 ELF、HEX、BIN、MAP。
- `firmware/build/ego1_cm3_itcm.hex`：Bootloader + 默认八灯流水应用合并后的 ITCM 镜像。
- [sim/itcm_init.hex](sim/itcm_init.hex)：Vivado 实际加载的合并镜像。
- [sim/itcm_init_fast.hex](sim/itcm_init_fast.hex)：仅供 RTL 仿真的 2 ms Bootloader 超时＋1 ms 流水步进加速镜像，不进入 bitstream。

本次使用的编译器是 xPack `arm-none-eabi-gcc 13.2.1`，现已固定在项目 `.tools/arm-gnu/`（可用 `ARM_GCC_BIN` 覆盖）。
Bootloader `text=976 B`、应用 `text=428 B`；合并镜像 4,203 个 32 位字、原始长度 16,812 B。在已安装该工具链的机器上：

```powershell
$env:ARM_GCC_BIN = 'C:\path\to\arm-none-eabi-gcc\bin'
$env:PYTHON      = 'C:\path\to\python.exe'
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_firmware.ps1
```

脚本总是生成可上传的 `firmware/build/app/ego1_app.bin`，并更新默认合并镜像与 `sim/itcm_init.hex`。
**只更新 C 时，接下来用 `scripts/upload_app.ps1` 上传即可，不要再运行 Vivado。**
只有要把新的默认应用重新固化进 bitstream（或改硬件）时，才执行下面的 Vivado 重建。Vivado 2018.3 在本机路径为
`C:\Xilinx\Vivado\2018.3\bin\vivado.bat`。

## Vivado 复现

最终工程 [vivado_prj/vivado_prj.xpr](vivado_prj/vivado_prj.xpr) 已保存为 EGO1 目标、全局综合、ITCM 初始化使能、
40 MHz 输出。直接重建：

```powershell
& 'C:\Xilinx\Vivado\2018.3\bin\vivado.bat' -mode batch -nojournal `
  -log build_logs\build.log -source scripts\ego1_build.tcl
```

其他脚本用途：

- [scripts/ego1_retarget.tcl](scripts/ego1_retarget.tcl)：从原始工程迁移器件、升级 IP、启用 ITCM 初始化。
- [scripts/ego1_clock_100m.tcl](scripts/ego1_clock_100m.tcl)：100 MHz 输入、40 MHz 输出并重新生成 BD。
- [scripts/ego1_impl.tcl](scripts/ego1_impl.tcl)：仅引脚/约束改动后从现有综合检查点重跑实现。
- [scripts/ego1_sim_selfcheck.tcl](scripts/ego1_sim_selfcheck.tcl)：运行自检 testbench。
- [scripts/ego1_sim_bootloader_upload.tcl](scripts/ego1_sim_bootloader_upload.tcl)：运行 Bootloader UART 上传的端到端 RTL 测试。
- [scripts/build_firmware.ps1](scripts/build_firmware.ps1)：编译 Bootloader 和重定位到 0x4000 的应用，合并 ITCM 镜像；`-FastSim` 产仿真专用镜像。
- [scripts/upload_app.ps1](scripts/upload_app.ps1)：PC 端 UART 上传器，不需 Vivado。具体用法见 [BOOTLOADER.md](BOOTLOADER.md)。
- [scripts/make_itcm_image.py](scripts/make_itcm_image.py)：合并 Bootloader/应用二进制为 ITCM 初始化文件。
- [scripts/hex2itcm.py](scripts/hex2itcm.py)：Intel HEX → ITCM 每行一个 32 位小端字的转换器；支持 GNU objcopy 的 0x03 起始地址记录。

## 交付物

- [flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit](flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit)：
  **最新 bitstream（Bootloader + 默认八灯流水应用）**，1,052,329 字节；
  SHA-256 `A8E76E32A790F4E1643FCE3304C74A9DE3EF2344E0FA4434233AA21D22280B86`。
- [flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.mcs](flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.mcs)
  与同名 `.prm`：对应的 16 MB x4 SPI 配置镜像；未对板载配置 Flash 执行烧写。
- [firmware/build/app/ego1_app.bin](firmware/build/app/ego1_app.bin)：**可直接通过 UART 上传的 428 字节应用**；
  [ego1_app.elf](firmware/build/app/ego1_app.elf) 为其 ELF，链接地址 `0x4000`。
- [firmware/build/boot/ego1_bootloader.elf](firmware/build/boot/ego1_bootloader.elf)：976 字节 Bootloader。
- [verification/SHA256SUMS.txt](verification/SHA256SUMS.txt)：上述最终产物、源码和主要验证记录的校验值。
- [verification](verification)：最新 Bootloader 的综合/时序、XSim 降级启动与 UART 上传日志。
- [firmware](firmware)：Bootloader 与应用源码、链接脚本、启动文件和编译产物。
- [BOOTLOADER.md](BOOTLOADER.md)：Bootloader 使用方法、协议、限制及验证说明。

历史版本保留在 `flash/archive/`：`EGO1_CortexM3_Flow8Direct_40MHz.*` 是已实物验证但**不带 Bootloader** 的直嵌八灯版本；
`EGO1_CortexM3_4LED_40MHz.*` 是最初的四灯版本。历史验证日志在 `verification/archive_flow8_direct/` 与
`verification/archive_4led/`。

## 验证记录

### 最新 Bootloader bitstream：综合、实现与时序通过

- 目标 `xc7a35tcsg324-1`，Vivado 2018.3，无黑盒；40 MHz。
- 综合资源：11,343 LUT、4,320 寄存器、32 BRAM Tile、3 DSP、18 IOB、1 MMCM。
- 布线优化后资源：11,042 LUT（53.09%）、4,070 寄存器（9.78%）、32 BRAM Tile（64.00%）、3 DSP、18 IO。
- 实现：113 Infos、54 Warnings、**0 Critical Warnings、0 Errors**，`write_bitstream completed successfully`。
- [最终时序报告](verification/timing_summary_routed.rpt)：Setup **WNS +0.933 ns / TNS 0 / 0 失败端点**，
  Hold **WHS +0.052 ns / THS 0 / 0 失败端点**，`All user specified timing constraints are met.`。
- 输出 [verification/vivado_build.log](verification/vivado_build.log) 是该次真实构建日志。

### Bootloader RTL 验证：两条路径均通过

硬件和时钟与直接版相同，仅 ITCM 初始内容变为 Bootloader+应用。为控制仿真时长，使用宏把 Bootloader 超时设 2 ms、
流水步进设 1 ms 并静默启动日志；协议、跳转、CRC、应用代码本身与正式版相同。正式值是 2000 ms 超时、200 ms/步。

1. **超时启动默认应用**：[sim_bootloader_fallback.log](verification/sim_bootloader_fallback.log)  
   Bootloader 从 0 运行，约 2.009 ms 后进入重定位到 `0x4000` 的应用；八个 one-hot 状态
   `80→40→20→10→08→04→02→01` 依次出现，`TEST_PASS`。验证了 MSP/VTOR 跳转、重定位启动、
   SysTick 中断接管，以及默认八灯流水。
2. **UART 上传并运行新应用**：[sim_bootloader_upload.log](verification/sim_bootloader_upload.log)  
   [tb_bootloader_upload.sv](sim/tb_bootloader_upload.sv) 以 115200 实发 `U`、12 字节头、136 字节演示程序
   （CRC-32 `0xF28B7252`）。Bootloader 三阶段 ACK、CRC 校验、写入 ITCM、跳转成功；串口随后收到上传应用输出的
   `UPLOAD DEMO OK`，GPIO 变成上传程序设置的 `10101010`，`TEST_PASS`。这证明**上传覆盖的代码实际在 M3 上执行**。
   演示程序仅用于测试，源码/二进制在 `sim/upload_demo/`。
3. **真实硬件 COM3 上传通过**：新 Bootloader bitstream 已在 `xc7a35t_0` 上烧录并启动；实机用
   [上传器](scripts/upload_app.ps1) 先上传 136 字节演示程序，Bootloader 返回 `Upload OK` 后串口实际收到
   `UPLOAD DEMO OK`；随后真实上传 428 字节正式应用（CRC-32 `0x5F3D1BCD`），返回 `Upload OK` 并收到
   `Hello World`。7 秒实时 COM3 抓包包含四组 `LED flow = D2_0 -> D2_7` 输出。板卡最后保持运行这份经
   Bootloader 上传的正式应用。证据在 `verification/hardware_bootloader_*.log` 与
   [hardware_bootloader_uart_capture.txt](verification/hardware_bootloader_uart_capture.txt)。
4. **一键脚本实机通过**：实际执行 [一键编译上传.bat](一键编译上传.bat)（调用 [build_and_upload.py](build_and_upload.py)），
   自动用自带 GCC 编译 `main.c`、生成 428 字节/CRC `0x5F3D1BCD` 的镜像、启动 hw_server、通过 JTAG
   重载现成 Bootloader bitstream 重启 CPU，再经 COM3 上传并收到应用输出 `Hello World`。
   全过程没有运行综合或生成新 bitstream，证据为 [oneclick_hardware_test.log](verification/oneclick_hardware_test.log)。
   该首次实测时脚本结束会关闭服务器；之后为稳定 COM3 访问改为保留后台 `hw_server` 供下次复用。

### 已上板验证的记录：Bootloader 版与早期直接版

实物已确认是红色 **EGO1 V2.2（ES-328-V2.2）**。经历：JP2 在 QSPI 侧时 Vivado 只见 `1234-tulA (0)`；
JP2 拨到 JTAG 侧后检测到 `xc7a35t_0` 并成功 PROGRAM。最初 4 灯版与后来 8 灯直接版都完成过实机烧录；
八灯直接版烧录后，用户明确反馈“**我看到流水灯闪烁了，没问题**”。

历史记录在 [verification/archive_flow8_direct/](verification/archive_flow8_direct/)：
`program_success.log` 证明八灯直接版 bitstream 下载成功，用户肉眼确认了八灯依次流动。
四灯版本时期的 [实际 COM3 抓包](verification/archive_4led/programmed_uart_capture.txt) 已收到多组
`Hello World` 和按键状态。八灯直接版的可见流水经用户肉眼确认，其 COM3 输出未单独抓包；RTL 已逐字节验证。

**最新 Bootloader 版也已完成真机验证**：完整记录见 [verification/hardware_verification.txt](verification/hardware_verification.txt)
及 [BOOTLOADER.md](BOOTLOADER.md)。以后运行流程：

1. 板卡有电且已加载 Bootloader bitstream 时，改 C 后运行 `build_firmware.ps1` 和 [upload_app.ps1](scripts/upload_app.ps1)，无需 Vivado。
2. 冷启动/掉电后需重新用 [scripts/ego1_program.tcl](scripts/ego1_program.tcl) 下载现有 Bootloader bitstream（不是重新综合）；
   Bootloader 约2秒后运行默认应用，或按脚本提示上传新应用。

BOOTLOADER.md 同时说明了限制：上传应用存于 ITCM RAM，掉电/重配置后恢复为 bitstream 内默认八灯应用，再上传即可；
若需掉电保存上传的 ARM 程序，需要另行实现外部 SPI Flash 存储（本版本没有做）。
