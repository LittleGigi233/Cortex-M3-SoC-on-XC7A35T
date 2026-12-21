param(
    [string]$Port = 'COM3',
    [int]$Baud = 115200,
    [string]$Image = 'firmware\build\app\ego1_app.bin',
    [int]$ResetWindowSeconds = 30
)

# Upload a new Cortex-M3 application binary to the resident EGO1 bootloader.
# No Vivado synthesis or FPGA reconfiguration is involved.
#
# Usage after rebuilding C:
#   powershell -ExecutionPolicy Bypass -File scripts\upload_app.ps1
# When prompted, short-press EGO1 RST (S6) or power-cycle the board.

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not [System.IO.Path]::IsPathRooted($Image)) {
    $Image = Join-Path $root $Image
}
if (-not (Test-Path -LiteralPath $Image)) {
    throw "Application binary not found: $Image. Run scripts\build_firmware.ps1 first."
}
$payload = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Image).Path)
if ($payload.Length -lt 8 -or $payload.Length -gt 49152) {
    throw "Application must be 8..49152 bytes, got $($payload.Length)."
}

# IEEE CRC-32 (reflected polynomial 0xEDB88320), matching firmware/bootloader.c.
# C# avoids Windows PowerShell's signed Int32 coercion in repeated bitwise ops.
$crcType = Add-Type -PassThru -TypeDefinition @'
using System;
public static class EgoCrc32 {
    public static uint Compute(byte[] data) {
        uint crc = 0xFFFFFFFFu;
        foreach (byte b in data) {
            crc ^= (uint)b;
            for (int j = 0; j < 8; j++) {
                crc = ((crc & 1u) != 0u) ? ((crc >> 1) ^ 0xEDB88320u) : (crc >> 1);
            }
        }
        return ~crc;
    }
}
'@
[uint32]$crc = $crcType::Compute($payload)

$serial = [System.IO.Ports.SerialPort]::new(
    $Port, $Baud, [System.IO.Ports.Parity]::None, 8, [System.IO.Ports.StopBits]::One)
# The guessing-game firmware intentionally prints UTF-8 Chinese. The .NET
# SerialPort default is ASCII, which would turn those bytes into '?'.
$serial.Encoding = [System.Text.Encoding]::UTF8
$serial.ReadTimeout = 100
$serial.WriteTimeout = 3000

function Read-Ack([System.IO.Ports.SerialPort]$p, [int]$timeoutMs) {
    $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($p.BytesToRead -gt 0) {
            $b = $p.ReadByte()
            if ($b -eq 0x06) { return $true }
            if ($b -eq 0x15) { return $false }
            # Ignore any trailing boot banner text, but report unexpected binary bytes.
            if ($b -lt 0x20 -or $b -gt 0x7E) {
                Write-Host ("Unexpected protocol byte 0x{0:X2}" -f $b)
            }
        } else {
            Start-Sleep -Milliseconds 2
        }
    }
    return $false
}

Write-Host "Application: $Image ($($payload.Length) bytes), CRC32 = 0x$('{0:X8}' -f $crc)"
try {
    $serial.Open()
} catch {
    throw "Cannot open $Port at $Baud baud. Make sure no serial terminal is using it. $($_.Exception.Message)"
}

try {
    if ($env:EGO1_AUTO_RESET -eq '1') {
        Write-Host "Waiting for the automatic Bootloader restart..."
    } else {
        Write-Host "Waiting for the EGO1 bootloader prompt."
        Write-Host "Please short-press EGO1 RST (S6), or switch power OFF and ON, within $ResetWindowSeconds seconds..."
    }
    $banner = ''
    $deadline = [DateTime]::UtcNow.AddSeconds($ResetWindowSeconds)
    while ([DateTime]::UtcNow -lt $deadline) {
        $banner += $serial.ReadExisting()
        if ($banner.Contains('[BOOT]')) { break }
        Start-Sleep -Milliseconds 20
    }
    if (-not $banner.Contains('[BOOT]')) {
        throw 'Bootloader prompt not seen. The board may still run an older design without the bootloader; press RST and retry.'
    }
    Write-Host ($banner.Trim())
    # Let the remainder of the banner drain, then discard text only.
    Start-Sleep -Milliseconds 250
    $null = $serial.ReadExisting()

    # Request upload mode.
    $serial.Write([byte[]](0x55), 0, 1)
    if (-not (Read-Ack $serial 2000)) { throw 'Bootloader did not acknowledge the U command.' }

    # Header: magic "BOOT", little-endian payload length, little-endian CRC-32.
    [byte[]]$header = @(0x42, 0x4F, 0x4F, 0x54)
    $header += [BitConverter]::GetBytes([uint32]$payload.Length)
    $header += [BitConverter]::GetBytes([uint32]$crc)
    $serial.Write($header, 0, $header.Length)
    if (-not (Read-Ack $serial 2000)) { throw 'Bootloader rejected the header or did not acknowledge it.' }

    Write-Host 'Uploading application through COM UART...'
    $serial.Write($payload, 0, $payload.Length)
    $ackTimeout = [Math]::Max(5000, [int]($payload.Length * 1000.0 / ($Baud / 10.0) + 3000))
    if (-not (Read-Ack $serial $ackTimeout)) {
        throw 'Upload was not acknowledged (CRC, length, timeout, or vector-table check failed).'
    }

    Write-Host 'Upload OK: bootloader accepted the CRC and jumped into the new M3 application.'
    Start-Sleep -Milliseconds 1200
    $appOutput = $serial.ReadExisting()
    if ($appOutput.Length -gt 0) {
        Write-Host '--- application UART output ---'
        Write-Host $appOutput
    }
} finally {
    if ($serial.IsOpen) { $serial.Close() }
    $serial.Dispose()
}
