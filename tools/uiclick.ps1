# uiclick.ps1 x y — клик mouse_event по клиентским координатам окна exfil (доказанно рабочий API)
param([int]$X, [int]$Y, [string]$ProcessName = "sri_runtime")
$src = @"
using System;
using System.Runtime.InteropServices;
public class UM {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr z, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    public struct POINT { public int X, Y; }
}
"@
Add-Type -TypeDefinition $src
$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'exfil' } | Select-Object -First 1
if (-not $p) { $p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1 }
if (-not $p) { Write-Output "no window"; exit 1 }
$HWND_TOPMOST = [IntPtr](-1)
[UM]::SetWindowPos($p.MainWindowHandle, $HWND_TOPMOST, 0, 0, 0, 0, 0x0001) | Out-Null
Start-Sleep -Milliseconds 250
$pt = New-Object UM+POINT; $pt.X = $X; $pt.Y = $Y
[UM]::ClientToScreen($p.MainWindowHandle, [ref]$pt) | Out-Null
[UM]::SetCursorPos($pt.X, $pt.Y) | Out-Null
Start-Sleep -Milliseconds 250
foreach ($i in 1..2) {
    [UM]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 70
    [UM]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 200
}
Write-Output "clicked client $X,$Y (screen $($pt.X),$($pt.Y)) x2"
