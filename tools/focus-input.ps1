# focus-input.ps1 -Script "k:W:down; w:2000; k:W:up; m:200:0"
# Даёт окну игры РЕАЛЬНЫЙ фокус ОС через AttachThreadInput, затем шлёт SendInput со скан-кодами.
param(
    [Parameter(Mandatory=$true)][string]$Script,
    [string]$ProcessName = "sri_runtime"
)
$src = @"
using System;
using System.Runtime.InteropServices;
public class WinInput {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int sz);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    public struct RECT { public int Left, Top, Right, Bottom; }
    public struct POINT { public int X, Y; }
    public struct INPUT { public uint type; public INPUTUNION u; }
    [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION {
        [FieldOffset(0)] public KEYBDINPUT ki;
        [FieldOffset(0)] public MOUSEINPUT mi;
    }
    public struct KEYBDINPUT { public ushort vk; public ushort scan; public uint flags; public uint time; public IntPtr extra; }
    public struct MOUSEINPUT { public int dx, dy; public uint data; public uint flags; public uint time; public IntPtr extra; }
}
"@
Add-Type -TypeDefinition $src

$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
     Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "no window"; exit 1 }
$hwnd = $p.MainWindowHandle

# Реальный фокус через AttachThreadInput — обход блокировки SetForegroundWindow
[WinInput]::ShowWindow($hwnd, 9) | Out-Null  # SW_RESTORE
$fgThread = [WinInput]::GetWindowThreadProcessId([WinInput]::GetForegroundWindow(), [IntPtr]::Zero)
$myThread = [WinInput]::GetCurrentThreadId()
$targetThread = [WinInput]::GetWindowThreadProcessId($hwnd, [IntPtr]::Zero)
[WinInput]::AttachThreadInput($myThread, $targetThread, $true) | Out-Null
[WinInput]::AttachThreadInput($fgThread, $targetThread, $true) | Out-Null
[WinInput]::BringWindowToTop($hwnd) | Out-Null
[WinInput]::SetForegroundWindow($hwnd) | Out-Null
[WinInput]::AttachThreadInput($myThread, $targetThread, $false) | Out-Null
[WinInput]::AttachThreadInput($fgThread, $targetThread, $false) | Out-Null
Start-Sleep -Milliseconds 400

# ставим реальный курсор в центр окна игры — иначе клики уходят в другие окна
$crect = New-Object WinInput+RECT
[WinInput]::GetClientRect($hwnd, [ref]$crect) | Out-Null
$pt = New-Object WinInput+POINT
$pt.X = [int](($crect.Right - $crect.Left) / 2); $pt.Y = [int](($crect.Bottom - $crect.Top) / 2)
[WinInput]::ClientToScreen($hwnd, [ref]$pt) | Out-Null
[WinInput]::SetCursorPos($pt.X, $pt.Y) | Out-Null

$scan = @{ "W"=0x11; "A"=0x1E; "S"=0x1F; "D"=0x20; "E"=0x12; "R"=0x13; "F"=0x21; "Q"=0x10;
           "Space"=0x39; "Shift"=0x2A; "Control"=0x1D; "Tab"=0x0F; "Escape"=0x01; "Enter"=0x1C;
           "D1"=0x02; "D2"=0x03; "D3"=0x04; "D4"=0x05; "D5"=0x06 }
$vk = @{ "W"=0x57; "A"=0x41; "S"=0x53; "D"=0x44; "E"=0x45; "R"=0x52; "F"=0x46; "Q"=0x51;
         "Space"=0x20; "Shift"=0xA0; "Control"=0xA2; "Tab"=0x09; "Escape"=0x1B; "Enter"=0x0D;
         "D1"=0x31; "D2"=0x32; "D3"=0x33; "D4"=0x34; "D5"=0x35 }

function Key($name, $down) {
    $inp = New-Object WinInput+INPUT
    $inp.type = 1
    $inp.u.ki.vk = $vk[$name]
    $inp.u.ki.scan = $scan[$name]
    $inp.u.ki.flags = 8  # KEYEVENTF_SCANCODE
    if (-not $down) { $inp.u.ki.flags = 8 -bor 2 }  # + KEYUP
    $size = [System.Runtime.InteropServices.Marshal]::SizeOf($inp)
    [WinInput]::SendInput(1, @($inp), $size) | Out-Null
}

function MouseMove($dx, $dy) {
    $inp = New-Object WinInput+INPUT
    $inp.type = 0
    $inp.u.mi.dx = $dx; $inp.u.mi.dy = $dy
    $inp.u.mi.flags = 1  # MOUSEEVENTF_MOVE
    $size = [System.Runtime.InteropServices.Marshal]::SizeOf($inp)
    [WinInput]::SendInput(1, @($inp), $size) | Out-Null
}

function MouseBtn($btn, $down) {
    $inp = New-Object WinInput+INPUT
    $inp.type = 0
    if ($btn -eq "left") { $inp.u.mi.flags = $down ? 2 : 4 } else { $inp.u.mi.flags = $down ? 8 : 16 }
    $size = [System.Runtime.InteropServices.Marshal]::SizeOf($inp)
    [WinInput]::SendInput(1, @($inp), $size) | Out-Null
}

foreach ($cmd in $Script.Split(";")) {
    $parts = $cmd.Trim().Split(":")
    if ($parts.Count -lt 2) { continue }
    switch ($parts[0]) {
        "k" {
            switch ($parts[2]) {
                "down" { Key $parts[1] $true }
                "up"   { Key $parts[1] $false }
                "tap"  { Key $parts[1] $true; Start-Sleep -Milliseconds 60; Key $parts[1] $false }
            }
        }
        "w" { Start-Sleep -Milliseconds ([int]$parts[1]) }
        "m" {
            $steps = 10
            for ($i = 0; $i -lt $steps; $i++) {
                MouseMove ([int]([int]$parts[1] / $steps)) ([int]([int]$parts[2] / $steps))
                Start-Sleep -Milliseconds 12
            }
        }
        "c"  { MouseBtn $parts[1] $true; Start-Sleep -Milliseconds 50; MouseBtn $parts[1] $false }
        "cd" { MouseBtn $parts[1] $true }
        "cu" { MouseBtn $parts[1] $false }
    }
}
Write-Output "input sent"
