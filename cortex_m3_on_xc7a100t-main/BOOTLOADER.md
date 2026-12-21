# EGO1 Cortex-M3 常驻 UART Bootloader

## 目标与效果

以前 ITCM 里直接只有应用程序，改一行 C 也要重新综合整套 FPGA 并烧 bitstream。
现在 bitstream 中固化的是一份“Bootloader + 默认八灯流水应用”的合并镜像：

```text
ITCM 0x0000_0000 ┌───────────────────────────────────────┐
                 │ Bootloader（实际 976 B，预留 16 KiB） │  bitstream 固化
0x0000_4000      ├───────────────────────────────────────┤
                 │ 应用 APP_BASE（最多 48 KiB）           │  可经 UART 覆盖
0x0001_0000      └───────────────────────────────────────┘
```

以后只改 C 时：

1. 用 Arm GCC 重新编译链接应用，得到 `firmware/build/app/ego1_app.bin`（链接地址 `0x4000`）；
2. 让板卡复位进入 Bootloader；
3. 通过现有 COM3（AXI UART，115200 8N1）上传原始 `.bin`；
4. Bootloader 校验长度、CRC-32 和向量表后写入 ITCM，设置 VTOR=0x4000、MSP 并跳到新应用。

**这个过程不需要打开 Vivado，不重新综合，也不重烧 FPGA bitstream。**

> 首次使用需要把带 Bootloader 的新 bitstream 烧进板卡一次。
> 应用保存在 FPGA 的 ITCM RAM 中：按 S6 逻辑复位后 Bootloader 与上传应用都保留。**掉电会丢失整个 FPGA SRAM
> 配置**；重新上电后需用 JTAG 重新下载已生成的 Bootloader bitstream（不用综合），此时运行的是 bitstream 内
> 默认八灯应用，再上传新应用即可。若要求掉电后还保存上传的 ARM 程序，要另外实现
> 外部 QSPI Flash 读写，本版本暂未做。

## 日常使用

**改应用 C 时只需一步：保存后双击项目根目录的
[一键编译上传.bat](一键编译上传.bat)，然后输入序号。**

它会调用 [build_and_upload.py](build_and_upload.py) 自动完成：

1. 自动扫描 `firmware/*.c` 并编号显示，例如 `[1] main.c`、`[2] guess_game.c`；输入序号选择要编译的应用
   （`bootloader.c` 是系统常驻程序，不作为应用列出）；
2. 用项目内自带的 `.tools/arm-gnu`（Arm GNU GCC 13.2.1）编译所选 C、链接到 `0x4000`、
   生成 `ego1_app.bin` 并计算 CRC-32；
3. 通过 COM3 等待 Bootloader，并自动用 JTAG **重新加载已经构建好的 Bootloader bitstream** 让 CPU 重启
   （只是重烧现成 .bit，约几秒；**不运行综合、不生成新 bitstream、不改 Verilog**）；
4. 发送 `U`、文件头、应用二进制和校验，跳到新程序并显示串口输出。

板卡需上电、JP2 在 JTAG 侧、Vivado 能识别 `xc7a35t`，且 COM3 没被串口助手占用。
成功后窗口会显示编译大小、CRC、`Upload OK` 和应用串口输出，按 Enter 关闭。
脚本使用/启动的后台 `hw_server` 会保留给下次复用，这样也能保持 FTDI COM3 访问稳定。
**重要：运行一键脚本前先关闭串口助手/关闭串口；等窗口显示 `[全部完成]` 后再重新打开串口。**
串口助手打开着 COM3 时上传器无法打开端口，脚本现在会在 JTAG 重启之前检测到并报错停止，
不会把板子切回默认应用；按提示关闭串口助手后重跑即可。
也可命令行运行：

```powershell
python build_and_upload.py
python build_and_upload.py --source guess_game.c   # 跳过菜单直接选文件
python build_and_upload.py --manual-reset   # 不用自动 JTAG 重启，改为提示你短按 S6
python build_and_upload.py --no-upload      # 只编译并生成 bin
```

如果不想让脚本自动重烧现成 bitstream，可加 `--manual-reset`：在脚本等待时短按 S6 或断电再上电即可。

底层脚本仍保留，等价的两步手动流程为：

```powershell
# 1. 重新编译 Bootloader、应用，更新默认合并镜像
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_firmware.ps1

# 2. 上传新应用（板卡需为已烧入 Bootloader 的 bitstream，COM3 未被串口助手占用）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\upload_app.ps1
```

第 2 步脚本（或一键脚本的 `--manual-reset`）会提示：

```text
Please short-press EGO1 RST (S6), or switch power OFF and ON ...
```

此时让板卡进入 Bootloader：短按复位 **S6**，或断电再上电，或把 JP2 保持在 JTAG 侧重新烧一次 Bootloader bitstream。
脚本看到 `[BOOT]` 提示后发送上传命令、文件头、数据和 CRC，成功后立即跳到新程序并显示其 UART 输出。
也可手动改端口或镜像：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\upload_app.ps1 -Port COM3 -Image firmware\build\app\ego1_app.bin
```

一键脚本的 Python 源码是 `build_and_upload.py`（兼容 Python 3.8+，只用标准库）；
`.bat` 只是选择本机 Python 并启动它的双击入口。ARM 交叉编译器已放在项目 `.tools/arm-gnu/`，无需联网安装。

### 第二个应用：`firmware/guess_game.c`

这是用户给出的 Python 猜数字程序的无操作系统 C/串口版本，放在与 `main.c` 同目录，菜单中选 `[2]`。
它完全通过 AXI UART（COM3，115200 8N1）输入输出；支持小数、负数、指数、退格、UTF-8 中文和字符回显。
每行可用显式 CR/LF/CRLF 立即提交，也可**不加任何换行**：发送完整数字后停止约 **0.5 秒**，
1 ms SysTick 空闲检测会自动补一个回车并提交。因此 CoderTools 网页即使“行结束符=无”，
直接输入 `456` 点发送，稍等就会回显 `456`、`大了` 和新的“请猜一个数:”。

- 初始 `counts=7`；非数字打印“请输入数字”，不加入 history、不扣次数；
- 初始答案是 `3.1415926941148647`；小数用 M3 的软件双精度计算（链接了 `libgcc.a`）。
- 普通猜数相等打印“答对了”，否则打印“大了”/“小了”并扣一次；7 次用完打印答案。
- 若前四次有效数字输入恰为 `114, 514, 78, 91`，第五次有效输入触发彩蛋：`answer=guess`，
  打印“答对了”，最终“答案是:”显示第五次数（例如输入42.7则显示42.7）。
- **重新开始**：在“请猜一个数:”处发送 `R` 或 `r`（可直接发送，无需换行；也接受 R 后加 CR/LF），
  立即把次数恢复为7、清空前五次记录、答案恢复为原π并重新提示。胜负后按任意键会打印“游戏结束”；
  此时直接按 `R/r` 也会重新开始，按其他键后程序会继续等待 `R/r`。
- 胜负后打印“按任意键结束... (发送 R 可重新开始)”；原流程的“任意键→游戏结束”仍保留。

为便于人用串口输入，普通答案比较采用 `1e-12` 容差，因此输入上面显示的16位小数也能一次答对；
彩蛋前四次整数比较严格等于原序列。实现不调用 `input/printf/scanf/msvcrt`，只靠本项目 UART 寄存器。

真机当前运行的就是包含空闲自动提交与 R 重开的最新版：**4336 字节，CRC-32 `0x2D909E92`**。

## Bootloader 行为

- 上电/复位从 `0x00000000` 运行，初始化 40 MHz 下的 SysTick 1 ms 时基和 AXI UART。
- 通过 UART 打出 `[BOOT] EGO1 Cortex-M3 UART bootloader v1.0`，打开约 **2000 ms** 上传窗口。
- 窗口内收到 ASCII `U`（或 `u`）即进入上传协议；否则等待期满后检查 `0x4000` 的向量表：
  - 初始 MSP 在 DTCM `0x20000000..0x20010000`，4 字节对齐；
  - 复位向量为 Thumb 地址（bit0=1）且位于 `0x4000..0xFFFF`。
  - 合法则关闭 Bootloader 的 SysTick，写 VTOR=0x4000、装载 MSP、`bx` 到复位向量。
- 上传内容覆盖 ITCM `0x4000..0xFFFF`，最多 **48 KiB**；默认应用只有 **428 字节**。
- 上传协议错误、超时、CRC 或向量表非法时返回 `NAK=0x15`、打印失败信息并停住，避免跳进损坏程序；
  按复位/重新上电再试。
- 上传并运行后，后续普通复位仍是 Bootloader 先运行（Bootloader 在下方 16 KiB，不会被应用覆盖），
  超时后直接启动 ITCM 中已更新的应用。只有 FPGA 重配置才会恢复 bitstream 里的默认应用。

## UART 上传协议

串口为现有 FTDI 通道 B（本机 COM3），115200 baud、8 数据位、无校验、1 停止位、无流控。
多字节整数均为小端：

| 方向 | 内容 | 说明 |
|---|---|---|
| PC → M3 | `U` (`0x55`) | 进入上传模式；也接受小写 `u` |
| M3 → PC | `ACK=0x06` 或 `NAK=0x15` | 确认命令 |
| PC → M3 | `"BOOT"` + `uint32 payload_len` + `uint32 crc32` | 12 字节文件头；`len=8..49152`；CRC-32/IEEE |
| M3 → PC | `ACK` | 文件头合法 |
| PC → M3 | `payload_len` 字节原始二进制 | 必须是链接在 `0x4000` 的应用 `.bin`，不是 Intel HEX |
| M3 → PC | `ACK`（成功）或 `NAK`（失败） | 成功后 M3 立刻跳到新程序 |

CRC-32 使用标准反射多项式 `0xEDB88320`，初值 `0xFFFFFFFF`，结果按位取反；与 Python `zlib.crc32` 一致。
例如当前默认应用的 `ego1_app.bin` 为 428 字节，CRC-32 为 `0x5F3D1BCD`。

## 构建产物

- [firmware/build/boot/ego1_bootloader.elf](firmware/build/boot/ego1_bootloader.elf)、`.bin`、`.hex`：常驻 Bootloader。
- [firmware/build/app/ego1_app.elf](firmware/build/app/ego1_app.elf)、`.hex`、`.bin`：位于 0x4000 的应用；`.bin` 即上传载荷。
- [firmware/build/ego1_cm3_itcm.hex](firmware/build/ego1_cm3_itcm.hex)：Bootloader 与默认应用合并后的 ITCM 初始化文件。
- [firmware/bootloader.c](firmware/bootloader.c)：UART 驱动、看门超时、协议、CRC、范围检查。
- [firmware/boot_jump.S](firmware/boot_jump.S)：设置 VTOR/MSP 并跳转的汇编桥。
- [firmware/linker_boot.ld](firmware/linker_boot.ld)、[firmware/linker_app.ld](firmware/linker_app.ld)：Bootloader/应用内存布局。
- [scripts/make_itcm_image.py](scripts/make_itcm_image.py)：把两个二进制放入 64 KiB ITCM 镜像并转成 IP 初始化格式。
- [scripts/upload_app.ps1](scripts/upload_app.ps1)：PC 端上传器（.NET SerialPort + CRC；不依赖 Vivado）。

## 验证

以下 RTL、构建和**真实 EGO1 硬件上传**均已实际执行。板卡归还后完成了新 Bootloader bitstream 的烧录、COM3 上传演示程序与正式 428 字节应用，并抓到了上传后应用的真实串口输出。

1. **编译/链接**
   - Bootloader：`.text=976 B`，入口/向量表 `0x00000000`，远小于预留 16 KiB；跳转桥 `jump_to_app` 位于 `0x2c0`，清零 SysTick 后写 `VTOR=0x4000`、`MSP`、`bx`。
   - 默认应用：`.text=428 B`，向量表移至 `0x00004000`，初始 MSP=`0x20010000`、Reset=`0x00004041`。
   - 合并镜像 4,203 个 32 位字、原始长度 16,812 B，默认应用二进制打包为 `firmware/build/app/ego1_app.bin`（428 B）。
2. **默认路径 RTL 仿真通过**  
   [sim_bootloader_fallback.log](verification/sim_bootloader_fallback.log)：
   XSim 用“静默 2 ms 超时 + 1 ms 流水”的仿真专用变体。Bootloader 从 0 运行，
   在约 2.009 ms 正确切到 `0x4000` 的默认应用；随后八个状态
   `10000000 → 01000000 → 00100000 → 00010000 → 00001000 → 00000100 → 00000010 → 00000001`
   全部依次出现，`TEST_PASS`。这验证了 MSP/VTOR 跳转、应用重定位、SysTick 中断交接和默认八灯流水。
3. **UART 上传新应用 RTL 仿真通过**  
   [sim_bootloader_upload.log](verification/sim_bootloader_upload.log)：
   测试平台 [tb_bootloader_upload.sv](sim/tb_bootloader_upload.sv) 模拟 PC 以 115200 实际发送
   `U`、12 字节头和 136 字节演示应用（`UPLOAD DEMO OK`，CRC-32 `0xF28B7252`）。
   Bootloader 对三个阶段的二进制 ACK、CRC 校验、ITCM 写入和跳转均正确；最后 UART 实际收到上传应用打印的
   `UPLOAD DEMO OK`，且 GPIO 被上传应用设为 `0xAA`，`TEST_PASS`。
   演示载荷源码/二进制位于 `sim/upload_demo/`；它不是默认固件，仅用于证明“上传覆盖后的代码确实执行了”。
4. **PC 上传器已在实机 COM3 端到端通过**
   - C# CRC-32 与 Python `zlib.crc32(ego1_app.bin)` 一致：`0x5F3D1BCD`。
   - 2026-12-21 20:05:37，新 Bootloader bitstream 在真实 `xc7a35t_0` 上烧录成功，`End of startup status: HIGH`；
     超时后默认八灯应用实际在 COM3 输出 `Hello World` 和新版 `LED flow = D2_0 -> D2_7` 行。
     见 [hardware_bootloader_program.log](verification/hardware_bootloader_program.log)。
   - 真机上传 136 字节演示程序（CRC-32 `0xF28B7252`）：脚本看到 Bootloader 提示、完成握手并报告
     `Upload OK`，随后实际串口收到 **`UPLOAD DEMO OK`**，证明新上传的代码覆盖并运行。
     见 [hardware_bootloader_upload_demo.log](verification/hardware_bootloader_upload_demo.log)。
   - 真机再上传正式 `ego1_app.bin`（428 字节，CRC-32 `0x5F3D1BCD`）：`Upload OK` 后立即收到应用打印的
     `Hello World`；随后的 7 秒 COM3 抓包包含四组完整的八灯流水输出，最后板卡保持运行这份刚上传的正式应用。
     见 [hardware_bootloader_upload_real_app.log](verification/hardware_bootloader_upload_real_app.log) 与
     [hardware_bootloader_uart_capture.txt](verification/hardware_bootloader_uart_capture.txt)。
5. **新 Bootloader bitstream 构建通过**
   - [flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit](flash/EGO1_CortexM3_Bootloader_Flow8_40MHz.bit)，
     1,052,329 字节；40 MHz、Setup WNS **+0.933 ns** / TNS 0、Hold WHS **+0.052 ns** / THS 0。
   - 两个真机上传之间重启 Bootloader 的方式是再次通过 JTAG 下载同一份已经构建好的 Bootloader bitstream；
     日常可直接按 RST(S6)。上传无需 Vivado。
6. **最终一键入口真机通过**
   - 首次版本实际运行 `一键编译上传.bat --no-pause`（内部调用 Python `build_and_upload.py`），脚本自动完成
     GCC 编译 → CRC → 启动临时 hw_server → JTAG 重载现成 Bootloader bitstream 重启 CPU → COM3 上传 →
     输出应用串口 `Hello World`，并在结束时关闭临时硬件服务器。未重新综合、未生成新 bitstream。
   - 完整控制台输出：[verification/oneclick_hardware_test.log](verification/oneclick_hardware_test.log)。
     该次是首次实测；其后为稳定 COM3 访问改为保留后台 `hw_server` 复用，不再在结束时关闭。
7. **多 C 编号菜单与猜数字游戏真机通过**
   - 实机运行 `一键编译上传.bat`，控制台列出 `[1] main.c`、`[2] guess_game.c`；输入 `2` 后 GCC 成功编译
     3796 字节游戏、CRC-32 `0x76FD23EB`，经 Bootloader 上传后 COM3 正确显示 UTF-8 中文启动提示。
   - 实机 UART 已逐项验证：非数字 `abc` 不扣次数；猜 `3` 显示“小了”，输入
     `3.1415926941148647` 显示“答对了/答案是/按任意键结束”，任意键后“游戏结束”；
     输入 `114,514,78,91,42.7` 第五次触发彩蛋，最终答案显示 `42.7`；
     连续七次输入 `0`，第七次后不再给新提示而直接显示原答案和结束提示。
   - 完整记录：[guess_game_hardware_test.txt](verification/guess_game_hardware_test.txt)、
     [编译日志](verification/guess_game_compile.log)、[上传日志](verification/guess_game_upload.log)、
     [彩蛋串口文本](verification/guess_game_easter_uart.txt)、[失败路径串口文本](verification/guess_game_loss_uart.txt)。
   - 最后再次用菜单 `1` 重新编译上传正式 `main.c`（428字节/CRC `0x5F3D1BCD`），板卡恢复默认八灯应用。
8. **最终4336字节版：无换行自动提交＋R重开，真机通过**
   - 最新源码重新编译上传：**4336字节，CRC-32 `0x2D909E92`**，实机COM3打印新提示
     “停止发送约0.5秒后自动提交”“猜数时发送 R 可重新开始；胜负后发送 R 也可重开”。
     见 [上传日志](verification/guess_game_restart_upload.log)。
   - 真机只发送 `456`（无CR/LF）：0.3秒时只看到回显，约0.8秒时已经收到“大了/请猜一个数”，证明空闲提交。
   - 发送裸 `R`（也无换行）约0.7秒后实际收到“游戏已重新开始，机会重新为 7 次。”。
   - 在真机走完彩蛋链 `114,514,78,91,42.7` 得答案42.7；在结束提示发送小写 `r`，
     实际收到“游戏结束/游戏已重新开始”；随后输入显示值π立即又答对、答案恢复
     `3.1415926941148647`，证明 answer 被复位。再发送非R键 `x` 后等待R并发送 `R`，也成功重开；
     重开后第一次只发 `42.7` 得到“大了”而不是彩蛋答对，证明 history 已清空。
   - 重开后连续7个 `0` 全部为“小了”，第7个后结束；再发送R成功重启，证明次数重新为7。
   - 原始串口文本：[重开/答案恢复测试](verification/guess_game_restart_uart.txt)、
     [耗尽次数后R重开测试](verification/guess_game_restart_after_loss_uart.txt)。
   - 测试结束时发送R使板卡停留在全新一局“请猜一个数:”，7次机会。
