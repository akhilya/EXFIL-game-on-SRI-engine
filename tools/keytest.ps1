Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class KeyInject {
    [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
}
"@
$SCANCODE = 0x0008
$EXT = 0x0001
$KEYUP = 0x0002
$SC_RIGHT = 0x4D
$proc = Get-Process sri_runtime,exfil -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { Write-Output "no game process"; exit 1 }
$hwnd = $proc.MainWindowHandle
[KeyInject]::SetForegroundWindow($hwnd) | Out-Null
Start-Sleep -Milliseconds 400
Write-Output ("focus: " + $(if ([KeyInject]::GetForegroundWindow() -eq $hwnd) { "OK" } else { "FAILED" }))
# зажать Right по скан-коду 1.5с
[KeyInject]::keybd_event(0, $SC_RIGHT, ($SCANCODE -bor $EXT), [UIntPtr]::Zero)
Start-Sleep -Milliseconds 1500
[KeyInject]::keybd_event(0, $SC_RIGHT, ($SCANCODE -bor $EXT -bor $KEYUP), [UIntPtr]::Zero)
Write-Output "key injected"
