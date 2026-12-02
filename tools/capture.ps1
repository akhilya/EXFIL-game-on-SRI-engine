# capture.ps1 [-ProcessName sri_runtime] [-Out path.png]
# Снимает окно через PrintWindow — работает со СКРЫТЫМИ окнами (SRI_HIDDEN),
# не выводит ничего на экран пользователя и не ворует фокус.
param(
    [string]$ProcessName = "sri_runtime",
    [string]$Out = "capture.png"
)

Add-Type -AssemblyName System.Drawing

$src = @"
using System;
using System.Runtime.InteropServices;
public class PW {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdcBlt, uint nFlags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT lpRect);
    public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
Add-Type -TypeDefinition $src

$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
     Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "no window for $ProcessName"; exit 1 }
$hwnd = $p.MainWindowHandle

$r = New-Object PW+RECT
[PW]::GetWindowRect($hwnd, [ref]$r) | Out-Null
$w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
if ($w -lt 10 -or $h -lt 10) { Write-Output "window has no size"; exit 1 }

$bmp = New-Object System.Drawing.Bitmap $w, $h
$g = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
# PW_RENDERFULLCONTENT = 2 (или 3 на новых Windows)
$ok = [PW]::PrintWindow($hwnd, $hdc, 2)
$g.ReleaseHdc($hdc)
$outDir = Split-Path (Resolve-Path (Get-Location)) -Parent
$bmp.Save((Join-Path (Get-Location) $Out))
$g.Dispose(); $bmp.Dispose()
Write-Output "captured $Out printwindow=$ok ${w}x${h}"
