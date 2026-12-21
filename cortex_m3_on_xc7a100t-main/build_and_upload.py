#!/usr/bin/env python3
"""One-click build + wireless-free UART update for the EGO1 Cortex-M3.

Normal use (double-click the companion .bat, or run: python build_and_upload.py):
  1. List the application .c files in firmware/ and let the user choose by number
     (or pass --source NAME), then compile/link that source for ITCM at 0x00004000.
  2. Compute CRC-32 and upload the raw app binary over COM3 to the resident
     Bootloader using the already hardware-verified PowerShell uploader.
  3. Automatically restart the Bootloader by reloading the EXISTING bootloader
     bitstream over JTAG (no synthesis, no new bitstream). A manual alternative
     is available with --manual-reset: press RST S6 when prompted instead.

Only the Python standard library is used by this orchestrator. Serial framing
is handled by scripts/upload_app.ps1; no pyserial installation is required.
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import zlib

ROOT = Path(__file__).resolve().parent
APP_BASE = 0x4000
ITCM_END = 0x10000
APP_MIN = 8
APP_MAX = ITCM_END - APP_BASE


def say(text: str) -> None:
    print(text, flush=True)


def pause_before_close(enabled: bool) -> None:
    if not enabled:
        return
    try:
        input("\n按 Enter 键关闭窗口...")
    except (EOFError, KeyboardInterrupt):
        pass


def find_toolchain() -> tuple[Path, Path]:
    """Return (gcc.exe, objcopy.exe), preferring the durable bundled copy."""
    candidates = []
    if os.environ.get("ARM_GCC_BIN"):
        candidates.append(Path(os.environ["ARM_GCC_BIN"]))
    candidates.append(ROOT / ".tools" / "arm-gnu" / "bin")
    candidates.append(
        Path(tempfile.gettempdir()) / "cm3_toolchain"
        / "xpack-arm-none-eabi-gcc-13.2.1-1.1-win32-x64" / "bin"
    )
    candidates.append(
        Path(tempfile.gettempdir()) / "cm3_toolchain"
        / "xpack-arm-none-eabi-gcc-13.2.1-1.1" / "bin"
    )
    on_path = shutil.which("arm-none-eabi-gcc")
    if on_path:
        candidates.append(Path(on_path).resolve().parent)
    for folder in candidates:
        gcc = folder / "arm-none-eabi-gcc.exe"
        objcopy = folder / "arm-none-eabi-objcopy.exe"
        if gcc.is_file() and objcopy.is_file():
            return gcc, objcopy
    raise RuntimeError(
        "找不到 ARM GCC。请保留项目内的 .tools\\arm-gnu 工具链，"
        "或设置环境变量 ARM_GCC_BIN 指向 arm-none-eabi-gcc.exe 所在 bin 目录。"
    )


def run_build_step(command: list[str], description: str) -> None:
    say(f"[编译] {description}")
    result = subprocess.run(command, cwd=str(ROOT))
    if result.returncode != 0:
        raise RuntimeError(f"{description}失败（退出码 {result.returncode}）")


def application_sources() -> list[Path]:
    """Application C files in firmware/, with main.c first and bootloader excluded."""
    firmware = ROOT / "firmware"
    files = [
        p for p in firmware.glob("*.c")
        if p.is_file() and p.name.lower() != "bootloader.c"
    ]
    files.sort(key=lambda p: (p.name.lower() != "main.c", p.name.lower()))
    return files


def choose_source(requested: str | None) -> Path:
    sources = application_sources()
    if not sources:
        raise RuntimeError(f"{ROOT / 'firmware'} 中没有可编译的应用 .c 文件。")
    say("可编译的应用 C 文件：")
    for i, src in enumerate(sources, 1):
        label = "  （八灯流水默认应用）" if src.name.lower() == "main.c" else ""
        say(f"  [{i}] {src.name}{label}")
    say("  （bootloader.c 是常驻 Bootloader，不在此菜单中）")
    if requested is None:
        try:
            requested = input("请输入要编译并上传的 C 文件序号: ").strip()
        except EOFError:
            raise RuntimeError("没有选择源文件；可加参数 --source main.c 或 --source guess_game.c。")
        if not requested:
            raise RuntimeError("未输入序号。")
    selected: Path | None = None
    if requested.isdigit():
        n = int(requested)
        if 1 <= n <= len(sources):
            selected = sources[n - 1]
    else:
        # Convenience: also accept a file name such as guess_game.c or guess_game.
        direct = Path(requested)
        candidates = [direct] if direct.is_absolute() else [ROOT / "firmware" / direct, ROOT / direct]
        for p in candidates:
            if p.is_file() and p.suffix.lower() == ".c" and p.name.lower() != "bootloader.c":
                selected = p.resolve()
                break
    if selected is None:
        raise RuntimeError(f"无效选择“{requested}”，请输入 1..{len(sources)} 的序号。")
    say(f"[已选择] {selected.name}")
    return selected


def compile_source(source: Path) -> tuple[Path, bytes, int]:
    gcc, objcopy = find_toolchain()
    firmware = ROOT / "firmware"
    outdir = ROOT / "firmware" / "build" / "app"
    outdir.mkdir(parents=True, exist_ok=True)
    source = source.resolve()
    if not source.is_file() or source.parent != firmware.resolve() or source.name.lower() == "bootloader.c":
        raise RuntimeError(f"不是可编译的应用源文件：{source}")

    common = [
        str(gcc), "-mcpu=cortex-m3", "-mthumb", "-Os", "-g3",
        "-ffreestanding", "-fno-builtin", "-ffunction-sections",
        "-fdata-sections", "-Wall", "-Wextra", "-Werror", "-nostdlib",
        "-I", str(firmware),
    ]
    startup_s = firmware / "startup.S"
    startup_o = outdir / "startup.o"
    main_o = outdir / (source.stem + ".o")
    elf = outdir / "ego1_app.elf"
    raw = outdir / "ego1_app.bin"
    ihex = outdir / "ego1_app.hex"
    mapfile = outdir / "ego1_app.map"
    linker = firmware / "linker_app.ld"

    run_build_step(
        [str(gcc), "-mcpu=cortex-m3", "-mthumb", "-x", "assembler-with-cpp",
         "-c", str(startup_s), "-o", str(startup_o)],
        "汇编启动文件 startup.S",
    )
    run_build_step(common + ["-c", str(source), "-o", str(main_o)],
                   f"编译 firmware/{source.name}")
    run_build_step(
        [str(gcc), "-mcpu=cortex-m3", "-mthumb", "-nostdlib", "-Wl,--gc-sections",
         "-Wl,-Map=" + str(mapfile), "-T", str(linker), str(startup_o),
         str(main_o), "-o", str(elf), "-lgcc"],
        "链接到应用地址 0x00004000",
    )
    run_build_step([str(objcopy), "-O", "ihex", str(elf), str(ihex)], "生成 HEX")
    run_build_step([str(objcopy), "-O", "binary", str(elf), str(raw)], "生成上传用二进制")

    payload = raw.read_bytes()
    if not (APP_MIN <= len(payload) <= APP_MAX):
        raise RuntimeError(
            f"应用大小 {len(payload)} 字节超出 Bootloader 允许的 {APP_MIN}..{APP_MAX} 字节"
        )
    sp = int.from_bytes(payload[0:4], "little")
    reset = int.from_bytes(payload[4:8], "little")
    if not (0x20000008 <= sp <= 0x20010000 and sp % 4 == 0):
        raise RuntimeError(f"编译结果的初始 MSP 异常：0x{sp:08X}")
    if not (APP_BASE <= (reset & ~1) < ITCM_END and (reset & 1)):
        raise RuntimeError(f"编译结果的 Reset 向量异常：0x{reset:08X}")
    crc = zlib.crc32(payload) & 0xFFFFFFFF
    say(f"[编译完成] {raw.name}: {len(payload)} 字节, CRC32=0x{crc:08X}")
    return raw, payload, crc


def find_vivado() -> tuple[Path, Path]:
    """Return (vivado.bat, hw_server.exe)."""
    candidates = []
    if os.environ.get("VIVADO_BIN"):
        candidates.append(Path(os.environ["VIVADO_BIN"]))
    if os.environ.get("XILINX_VIVADO"):
        candidates.append(Path(os.environ["XILINX_VIVADO"]) / "bin")
    candidates += [
        Path(r"C:\Xilinx\Vivado\2018.3\bin"),
        Path(r"D:\Xilinx\Vivado\2018.3\bin"),
        Path(r"D:\Vivado\Vivado\2018.3\bin"),
    ]
    which = shutil.which("vivado.bat") or shutil.which("vivado")
    if which:
        candidates.append(Path(which).resolve().parent)
    for folder in candidates:
        vivado = folder / "vivado.bat"
        hw_server = folder / "unwrapped" / "win64.o" / "hw_server.exe"
        if vivado.is_file() and hw_server.is_file():
            return vivado, hw_server
    raise RuntimeError("找不到 Vivado 2018.3，请设置 VIVADO_BIN 指向其 bin 目录。")


def tcp_port_open(port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.settimeout(0.25)
        return sock.connect_ex(("127.0.0.1", port)) == 0


def auto_upload(payload_path: Path, port: str, reset_window: int) -> None:
    """Start uploader, reset CPU by reloading existing bitstream.

    Keep hw_server alive after this script exits. Besides making the next click
    faster, this keeps the FTDI channel-A/D2XX handle in a stable state so
    channel B remains available as a Windows VCP (COM3). Abruptly killing the
    server can make Windows deny access to COM3 until the USB cable is replugged.
    """
    powershell = shutil.which("powershell.exe") or shutil.which("powershell")
    if not powershell:
        raise RuntimeError("找不到 powershell.exe，无法运行串口上传后端。")
    uploader_script = ROOT / "scripts" / "upload_app.ps1"
    program_script = ROOT / "scripts" / "ego1_program.tcl"
    old_bitstream = ROOT / "flash" / "EGO1_CortexM3_Bootloader_Flow8_40MHz.bit"
    for required in (uploader_script, program_script, old_bitstream):
        if not required.is_file():
            raise RuntimeError(f"缺少上传所需文件：{required}")

    vivado, hw_server = find_vivado()
    logs = ROOT / "build_logs"
    logs.mkdir(exist_ok=True)
    uploader = None
    try:
        if not tcp_port_open(3121):
            say("[自动重启] 启动后台硬件服务器并准备重新加载现成 Bootloader bitstream（不再综合）...")
            hw_process = subprocess.Popen(
                [str(hw_server), "-s", "TCP:127.0.0.1:3121"],
                cwd=str(ROOT), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            deadline = time.time() + 10.0
            while time.time() < deadline and not tcp_port_open(3121):
                if hw_process.poll() is not None:
                    raise RuntimeError("后台 hw_server 启动失败。")
                time.sleep(0.1)
            if not tcp_port_open(3121):
                raise RuntimeError("等待 hw_server 端口 3121 超时。")
        else:
            say("[自动重启] 复用已在运行的 hw_server。")

        # Open COM first and let the proven PowerShell uploader wait for [BOOT].
        uploader_cmd = [
            powershell, "-NoProfile", "-ExecutionPolicy", "Bypass",
            "-File", str(uploader_script), "-Image", str(payload_path),
            "-Port", port, "-ResetWindowSeconds", str(reset_window),
        ]
        uploader_env = os.environ.copy()
        uploader_env["EGO1_AUTO_RESET"] = "1"
        uploader = subprocess.Popen(uploader_cmd, cwd=str(ROOT), env=uploader_env)
        time.sleep(1.0)  # let the COM port open and the uploader print its prompt
        if uploader.poll() is not None:
            rc = uploader.returncode
            uploader = None
            raise RuntimeError(
                f"无法打开 {port}（上传器退出码 {rc}）。串口可能正被串口助手占用："
                "请先关闭串口助手/释放串口，再重新双击脚本。"
                "本次尚未触发自动重启，不会把板卡切换回默认应用。"
            )

        say("[自动重启] 通过 JTAG 重新加载已有 Bootloader bitstream，不运行综合、不生成新 bitstream...")
        program_log = logs / "oneclick_program.log"
        result = subprocess.run(
            [str(vivado), "-mode", "batch", "-nojournal", "-log", str(program_log),
             "-notrace", "-source", str(program_script)],
            cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, encoding="utf-8", errors="replace",
        )
        if result.returncode != 0 or "EGO1_PROGRAM_COMPLETE" not in result.stdout:
            try:
                uploader.terminate()
            except OSError:
                pass
            tail = "\n".join(result.stdout.splitlines()[-12:])
            raise RuntimeError(
                "自动重启 Bootloader 失败。请确认 EGO1 已上电、JP2 在 JTAG 侧、"
                "Vivado 能识别 xc7a35t。\n" + tail
            )
        say("[自动重启完成] FPGA 已重新配置，Bootloader 正在接收新应用...")
        uploader_rc = uploader.wait(timeout=reset_window + 30)
        uploader = None
        if uploader_rc != 0:
            raise RuntimeError(f"串口上传失败（上传器退出码 {uploader_rc}）。")
    finally:
        if uploader is not None and uploader.poll() is None:
            try:
                uploader.terminate()
            except OSError:
                pass


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass
    ap = argparse.ArgumentParser(
        description="一键编译选定 C 文件并通过 COM3 Bootloader 上传到 EGO1 Cortex-M3")
    ap.add_argument("--source", help="要编译的 firmware/*.c 文件名（不填则显示编号菜单供选择）")
    ap.add_argument("--port", default="COM3", help="EGO1 FTDI 串口名（默认 COM3）")
    ap.add_argument("--manual-reset", action="store_true",
                    help="不自动用 JTAG 重载 bitstream；改为等待用户短按 RST(S6)")
    ap.add_argument("--reset-wait", type=int, default=30,
                    help="等待 Bootloader 提示的秒数（默认 30）")
    ap.add_argument("--no-upload", action="store_true", help="只编译，不碰板卡")
    ap.add_argument("--no-pause", action="store_true", help="结束时不等待 Enter（批处理/自动化用）")
    args = ap.parse_args()
    do_pause = (not args.no_pause) and (sys.stdin is not None)
    try:
        say("=" * 62)
        say("EGO1 Cortex-M3 一键编译并上传  (只改 C，不重新综合 FPGA)")
        say("=" * 62)
        source = choose_source(args.source)
        payload_path, payload, crc = compile_source(source)
        if args.no_upload:
            say("[完成] 仅编译；已生成 " + str(payload_path))
            pause_before_close(do_pause)
            return 0
        if args.manual_reset:
            powershell = shutil.which("powershell.exe") or shutil.which("powershell")
            if not powershell:
                raise RuntimeError("找不到 powershell.exe")
            uploader = [
                powershell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                str(ROOT / "scripts" / "upload_app.ps1"),
                "-Image", str(payload_path), "-Port", args.port,
                "-ResetWindowSeconds", str(args.reset_wait),
            ]
            rc = subprocess.run(uploader, cwd=str(ROOT)).returncode
            if rc != 0:
                raise RuntimeError(f"串口上传失败（退出码 {rc}）")
        else:
            auto_upload(payload_path, args.port, args.reset_wait)
        say(f"\n[全部完成] {source.name} 已重新编译，并由 Bootloader 上传到 M3 运行。")
        say("以后修改 firmware 下的应用 C 文件，再双击 一键编译上传.bat，按编号选择即可。")
        pause_before_close(do_pause)
        return 0
    except Exception as exc:
        say("\n[失败] " + str(exc))
        pause_before_close(do_pause)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
