# flicker_capture.ps1 — серийный захват кадров окна игры через PrintWindow.
# Работает со скрытыми и видимыми окнами, пишет JPEG + timestamps.csv
# Использование: powershell -File flicker_capture.ps1 -ProcessName exfil -OutDir shots\run1 -Seconds 30 -IntervalMs 250
param(
    [string]$ProcessName = "exfil",
    [string]$OutDir = "shots\flicker",
    [int]$Seconds = 30,
    [int]$IntervalMs = 200,
    [int]$JpegQuality = 92
)

Add-Type -AssemblyName System.Drawing

$src = @"
using System;
using System.Runtime.InteropServices;
public class PWF {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdcBlt, uint nFlags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT lpRect);
    public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
Add-Type -TypeDefinition $src

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
     Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "no window for $ProcessName"; exit 1 }
$hwnd = $p.MainWindowHandle

$r = New-Object PWF+RECT
[PWF]::GetWindowRect($hwnd, [ref]$r) | Out-Null
$w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
if ($w -lt 10 -or $h -lt 10) { Write-Output "window has no size"; exit 1 }

# JPEG encoder params
$encoder = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" }
$ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
$ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$JpegQuality)

$csv = New-Object System.Text.StringBuilder
[void]$csv.AppendLine("frame,ms")

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$endMs = $Seconds * 1000
$i = 0
$nextAt = 0
while ($sw.ElapsedMilliseconds -lt $endMs) {
    if ($sw.ElapsedMilliseconds -lt $nextAt) { Start-Sleep -Milliseconds 15; continue }
    $stamp = $sw.ElapsedMilliseconds
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [void][PWF]::PrintWindow($hwnd, $hdc, 2)
    $g.ReleaseHdc($hdc)
    $name = "f{0:d4}.jpg" -f $i
    $bmp.Save((Join-Path $OutDir $name), $encoder, $ep)
    $g.Dispose(); $bmp.Dispose()
    [void]$csv.AppendLine("$i,$stamp")
    $i++
    $nextAt = $stamp + $IntervalMs
}
[System.IO.File]::WriteAllText((Join-Path $OutDir "timestamps.csv"), $csv.ToString())
Write-Output "captured $i frames in $($sw.ElapsedMilliseconds)ms"
