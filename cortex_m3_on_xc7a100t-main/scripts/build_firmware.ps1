param(
    [string]$ToolchainBin = $env:ARM_GCC_BIN,
    [string]$Python = $env:PYTHON,
    [switch]$FastSim
)

# Build the resident UART bootloader and the application as separate binaries.
# Normal build: firmware/build/{boot,app}/... plus firmware/build/ego1_cm3_itcm.hex
#               copied to sim/itcm_init.hex for the bitstream.
# -FastSim: simulation-only short boot timeout / silent boot + 1 ms LED steps,
#           written to firmware/build_sim and sim/itcm_init_fast.hex.
# Toolchain tested: xPack GNU Arm Embedded GCC 13.2.1 (arm-none-eabi-gcc).
$ErrorActionPreference = 'Stop'
if (-not $ToolchainBin) {
    $bundledBin = Join-Path (Split-Path $PSScriptRoot -Parent) '.tools\arm-gnu\bin'
    if (Test-Path -LiteralPath (Join-Path $bundledBin 'arm-none-eabi-gcc.exe')) {
        $ToolchainBin = $bundledBin
    } else {
        $gccCmd = Get-Command arm-none-eabi-gcc.exe -ErrorAction SilentlyContinue
        if (-not $gccCmd) { throw 'Bundled .tools\arm-gnu not found. Set ARM_GCC_BIN or add arm-none-eabi-gcc.exe to PATH.' }
        $ToolchainBin = Split-Path $gccCmd.Source -Parent
    }
}
if (-not $Python) {
    $pyCmd = Get-Command python.exe -ErrorAction SilentlyContinue
    if (-not $pyCmd) { throw 'Set PYTHON to a Python interpreter, or add python.exe to PATH.' }
    $Python = $pyCmd.Source
}

$root = Split-Path $PSScriptRoot -Parent
if ($FastSim) {
    $outDir = Join-Path $root 'firmware\build_sim'
    $bootDefines = @('-DBOOT_WAIT_MS=2u', '-DBOOT_SILENT')
    $appDefines = @('-DLED_FLOW_STEP_MS=1u')
    $itcmOut = 'sim\itcm_init_fast.hex'
} else {
    $outDir = Join-Path $root 'firmware\build'
    $bootDefines = @()
    $appDefines = @()
    $itcmOut = 'sim\itcm_init.hex'
}
$bootDir = Join-Path $outDir 'boot'
$appDir = Join-Path $outDir 'app'
New-Item -ItemType Directory -Force -Path $bootDir, $appDir | Out-Null
$env:PATH = "$ToolchainBin;$env:PATH"
$gcc = Join-Path $ToolchainBin 'arm-none-eabi-gcc.exe'
$objcopy = Join-Path $ToolchainBin 'arm-none-eabi-objcopy.exe'
$size = Join-Path $ToolchainBin 'arm-none-eabi-size.exe'

$common = @('-mcpu=cortex-m3','-mthumb','-Os','-g3','-ffreestanding','-fno-builtin',
            '-ffunction-sections','-fdata-sections','-Wall','-Wextra','-Werror','-nostdlib','-I','firmware')
$linkCommon = @('-mcpu=cortex-m3','-mthumb','-nostdlib','-Wl,--gc-sections')

function Invoke-Checked([string]$exe, [string[]]$arguments, [string]$what) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}

Push-Location $root
try {
    # One startup object is shared by the boot and application images.
    $startupObj = Join-Path $bootDir 'startup.o'
    Invoke-Checked $gcc @('-mcpu=cortex-m3','-mthumb','-x','assembler-with-cpp','-c','firmware\startup.S','-o',$startupObj) 'startup assembly'

    # Resident bootloader.
    $bootObj = Join-Path $bootDir 'bootloader.o'
    $jumpObj = Join-Path $bootDir 'boot_jump.o'
    $bootElf = Join-Path $bootDir 'ego1_bootloader.elf'
    $bootBin = Join-Path $bootDir 'ego1_bootloader.bin'
    Invoke-Checked $gcc @($common + $bootDefines + @('-c','firmware\bootloader.c','-o',$bootObj)) 'bootloader compile'
    Invoke-Checked $gcc @('-mcpu=cortex-m3','-mthumb','-x','assembler-with-cpp','-c','firmware\boot_jump.S','-o',$jumpObj) 'boot jump assembly'
    $bootMapArg = '-Wl,-Map=' + (Join-Path $bootDir 'ego1_bootloader.map')
    $bootLinkArgs = @($linkCommon) + @($bootMapArg,'-T','firmware\linker_boot.ld',$startupObj,$bootObj,$jumpObj,'-o',$bootElf)
    Invoke-Checked $gcc $bootLinkArgs 'bootloader link'
    Invoke-Checked $objcopy @('-O','ihex',$bootElf,(Join-Path $bootDir 'ego1_bootloader.hex')) 'bootloader ihex'
    Invoke-Checked $objcopy @('-O','binary',$bootElf,$bootBin) 'bootloader binary'

    # Application linked at APP_BASE = 0x4000. This .bin is also the upload payload.
    $appObj = Join-Path $appDir 'main.o'
    $appElf = Join-Path $appDir 'ego1_app.elf'
    $appBin = Join-Path $appDir 'ego1_app.bin'
    Invoke-Checked $gcc @($common + $appDefines + @('-c','firmware\main.c','-o',$appObj)) 'application compile'
    $appMapArg = '-Wl,-Map=' + (Join-Path $appDir 'ego1_app.map')
    $appLinkArgs = @($linkCommon) + @($appMapArg,'-T','firmware\linker_app.ld',$startupObj,$appObj,'-o',$appElf)
    Invoke-Checked $gcc $appLinkArgs 'application link'
    Invoke-Checked $objcopy @('-O','ihex',$appElf,(Join-Path $appDir 'ego1_app.hex')) 'application ihex'
    Invoke-Checked $objcopy @('-O','binary',$appElf,$appBin) 'application binary'

    Write-Host 'Bootloader image:'
    & $size $bootElf
    Write-Host 'Application image:'
    & $size $appElf
    if ($LASTEXITCODE -ne 0) { throw 'size failed' }

    $bootBytes = (Get-Item $bootBin).Length
    if ($bootBytes -gt 0x4000) { throw "Bootloader is $bootBytes bytes, exceeds 16 KiB window." }
    $appBytes = (Get-Item $appBin).Length
    if ($appBytes -gt 0xC000) { throw "Application is $appBytes bytes, exceeds 48 KiB window." }

    $combinedDir = if ($FastSim) { $outDir } else { Join-Path $root 'firmware\build' }
    $combined = Join-Path $combinedDir 'ego1_cm3_itcm.hex'
    $raw = Join-Path $combinedDir 'ego1_cm3_itcm_image.bin'
    Invoke-Checked $Python @('-X','utf8','scripts\make_itcm_image.py','--boot',$bootBin,'--app',$appBin,'--app-base','0x4000','--itcm-size','0x10000','--out',$combined,'--raw-out',$raw) 'ITCM image merge'
    if (-not $FastSim) {
        Copy-Item -LiteralPath $combined -Destination (Join-Path $root 'sim\itcm_init.hex') -Force
        Write-Host 'Updated firmware/build/ego1_cm3_itcm.hex, sim/itcm_init.hex and uploadable firmware/build/app/ego1_app.bin.'
    } else {
        Copy-Item -LiteralPath $combined -Destination (Join-Path $root 'sim\itcm_init_fast.hex') -Force
        Write-Host 'Updated simulation-only sim/itcm_init_fast.hex (silent 2 ms boot wait, 1 ms flow steps).'
    }
}
finally {
    Pop-Location
}
