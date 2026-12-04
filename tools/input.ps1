# input.ps1 -Script "k:W:down; w:1000; k:W:up; m:150:0; c:left; c:right"
# Injects real input events (SendInput) — works with raw-input games.
# Commands (semicolon-separated):
#   k:<key>:down|up|tap   keyboard key by name (W,A,S,D,Space,Shift,Control,R,Tab,Escape,F,E,D1..D9, ...)
#   w:<ms>                wait milliseconds
#   m:<dx>:<dy>           relative mouse move (pixels)
#   c:left|right|middle   mouse click (down+up)
#   cd:left|right|middle  mouse button down only
#   cu:left|right|middle  mouse button up only
param(
    [Parameter(Mandatory=$true)][string]$Script,
    [string]$ProcessName = "sri_runtime",
    [int]$SettleMs = 400
)

Add-Type -AssemblyName System.Windows.Forms

$src = @"
using System;
using System.Runtime.InteropServices;
using System.Threading;

public class RawInput {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    [StructLayout(LayoutKind.Sequential)]
    public struct INPUT {
        public uint type;
        public INPUTUNION u;
    }
    [StructLayout(LayoutKind.Explicit)]
    public struct INPUTUNION {
        [FieldOffset(0)] public KEYBDINPUT ki;
        [FieldOffset(0)] public MOUSEINPUT mi;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct KEYBDINPUT {
        public ushort wVk;
        public ushort wScan;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct MOUSEINPUT {
        public int dx;
        public int dy;
        public uint mouseData;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    const uint INPUT_MOUSE = 0, INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_KEYUP = 0x0002, KEYEVENTF_SCANCODE = 0x0008;
    const uint MOUSEEVENTF_MOVE = 0x0001, MOUSEEVENTF_LEFTDOWN = 0x0002, MOUSEEVENTF_LEFTUP = 0x0004,
               MOUSEEVENTF_RIGHTDOWN = 0x0008, MOUSEEVENTF_RIGHTUP = 0x0010,
               MOUSEEVENTF_MIDDLEDOWN = 0x0020, MOUSEEVENTF_MIDDLEUP = 0x0040;

    public static void Key(ushort vk, bool up) {
        INPUT[] input = new INPUT[1];
        input[0].type = INPUT_KEYBOARD;
        input[0].u.ki = new KEYBDINPUT { wVk = vk, wScan = 0, dwFlags = up ? KEYEVENTF_KEYUP : 0, time = 0, dwExtraInfo = IntPtr.Zero };
        SendInput(1, input, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void MouseMove(int dx, int dy) {
        INPUT[] input = new INPUT[1];
        input[0].type = INPUT_MOUSE;
        input[0].u.mi = new MOUSEINPUT { dx = dx, dy = dy, mouseData = 0, dwFlags = MOUSEEVENTF_MOVE, time = 0, dwExtraInfo = IntPtr.Zero };
        SendInput(1, input, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void MouseButton(uint downFlag, uint upFlag, bool up) {
        INPUT[] input = new INPUT[1];
        input[0].type = INPUT_MOUSE;
        input[0].u.mi = new MOUSEINPUT { dx = 0, dy = 0, mouseData = 0, dwFlags = up ? upFlag : downFlag, time = 0, dwExtraInfo = IntPtr.Zero };
        SendInput(1, input, Marshal.SizeOf(typeof(INPUT)));
    }
}
"@

Add-Type -TypeDefinition $src -ReferencedAssemblies System.Windows.Forms

$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
     Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "no window for $ProcessName"; exit 1 }
[RawInput]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
Start-Sleep -Milliseconds $SettleMs

$vkMap = @{
    "W"=0x57; "A"=0x41; "S"=0x53; "D"=0x44; "R"=0x52; "F"=0x46; "E"=0x45; "Q"=0x51;
    "Space"=0x20; "Shift"=0xA0; "Control"=0xA2; "Tab"=0x09; "Escape"=0x1B;
    "D1"=0x31; "D2"=0x32; "D3"=0x33; "D4"=0x34; "D5"=0x35; "Enter"=0x0D;
}
$btnMap = @{ "left"=@(0x0002,0x0004); "right"=@(0x0008,0x0010); "middle"=@(0x0020,0x0040) }

foreach ($cmd in $Script.Split(";")) {
    $parts = $cmd.Trim().Split(":")
    if ($parts.Count -lt 2) { continue }
    switch ($parts[0]) {
        "k" {
            $vk = [uint16]$vkMap[$parts[1]]
            switch ($parts[2]) {
                "down" { [RawInput]::Key($vk, $false) }
                "up"   { [RawInput]::Key($vk, $true) }
                "tap"  { [RawInput]::Key($vk, $false); Start-Sleep -Milliseconds 40; [RawInput]::Key($vk, $true) }
            }
        }
        "w" { Start-Sleep -Milliseconds ([int]$parts[1]) }
        "m" {
            # move in small steps so the game latches several frames of delta
            $dx = [int]$parts[1]; $dy = [int]$parts[2]
            $steps = [Math]::Max(1, [Math]::Min(20, [Math]::Abs($dx) + [Math]::Abs($dy)) / 5)
            for ($i = 0; $i -lt $steps; $i++) {
                [RawInput]::MouseMove([int]($dx/$steps), [int]($dy/$steps))
                Start-Sleep -Milliseconds 12
            }
        }
        "c"  { $f = $btnMap[$parts[1]]; [RawInput]::MouseButton($f[0], $f[1], $false); Start-Sleep -Milliseconds 40; [RawInput]::MouseButton($f[0], $f[1], $true) }
        "cd" { $f = $btnMap[$parts[1]]; [RawInput]::MouseButton($f[0], $f[1], $false) }
        "cu" { $f = $btnMap[$parts[1]]; [RawInput]::MouseButton($f[0], $f[1], $true) }
    }
}
Write-Output "input sent"
