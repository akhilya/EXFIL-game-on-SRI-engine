# sendclick.ps1 x y — аппаратный клик SendInput по экранным координатам (путь реальной мыши)
param([int]$X, [int]$Y, [string]$ProcessName = "sri_runtime")
$src = @"
using System;
using System.Runtime.InteropServices;
public class HW {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] p, int cb);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr z, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public MOUSEINPUT mi; }
    [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr extra; }
}
"@
Add-Type -TypeDefinition $src
$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'exfil' } | Select-Object -First 1
if (-not $p) { $p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1 }
if (-not $p) { Write-Output "no window"; exit 1 }
# окно в (0,0) для предсказуемости экранных координат
[HW]::SetWindowPos($p.MainWindowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x0001) | Out-Null
Start-Sleep -Milliseconds 200
# передвигаем курсор и кликаем: down+up дважды (первый съедается активацией)
[HW]::SetCursorPos($X, $Y) | Out-Null
Start-Sleep -Milliseconds 150
foreach ($i in 1..2) {
    $down = New-Object HW+INPUT; $down.type = 0; $down.mi.dwFlags = 0x0002  # LEFTDOWN
    $up = New-Object HW+INPUT; $up.type = 0; $up.mi.dwFlags = 0x0004        # LEFTUP
    [HW]::SendInput(1, @($down), [System.Runtime.InteropServices.Marshal]::SizeOf($down)) | Out-Null
    Start-Sleep -Milliseconds 60
    [HW]::SendInput(1, @($up), [System.Runtime.InteropServices.Marshal]::SizeOf($up)) | Out-Null
    Start-Sleep -Milliseconds 150
}
Write-Output "clicked at $X,$Y twice"
