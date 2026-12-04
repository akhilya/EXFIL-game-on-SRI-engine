# postinput.ps1 -Script "k:W:down; w:1000; k:W:up; c:left"
# Sends input directly to the game window via PostMessage — immune to OS focus stealing.
# Commands (semicolon-separated):
#   k:<key>:down|up|tap   key by name (W,A,S,D,E,R,F,Q,Space,Shift,Control,Tab,Escape,D1..D5,Enter)
#   w:<ms>                wait milliseconds
#   m:<dx>:<dy>           relative mouse move approximation (series of WM_MOUSEMOVE)
#   c:left|right          mouse click at window center
#   cd:cu:left|right      mouse down/up only
param(
    [Parameter(Mandatory=$true)][string]$Script,
    [string]$ProcessName = "sri_runtime"
)

$src = @"
using System;
using System.Runtime.InteropServices;
public class Poster {
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
Add-Type -TypeDefinition $src

$p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
     Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "no window for $ProcessName"; exit 1 }
$hwnd = $p.MainWindowHandle

# Grant logical focus inside the engine, then the OS foreground as a bonus.
[Poster]::PostMessageW($hwnd, 0x0007, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null  # WM_SETFOCUS
[Poster]::SetForegroundWindow($hwnd) | Out-Null
Start-Sleep -Milliseconds 300

$keys = @{
    "W"=@(0x57,0x11); "A"=@(0x41,0x1E); "S"=@(0x53,0x1F); "D"=@(0x44,0x20)
    "E"=@(0x45,0x12); "R"=@(0x52,0x13); "F"=@(0x46,0x21); "Q"=@(0x51,0x10)
    "Space"=@(0x20,0x39); "Shift"=@(0xA0,0x2A); "Control"=@(0xA2,0x1D)
    "Tab"=@(0x09,0x0F); "Escape"=@(0x1B,0x01); "Enter"=@(0x0D,0x1C)
    "D1"=@(0x31,0x02); "D2"=@(0x32,0x03); "D3"=@(0x33,0x04); "D4"=@(0x34,0x05); "D5"=@(0x35,0x06)
}

function KeyMsg($vk, $scan, $down) {
    $lp = 1 -bor ($scan -shl 16)
    if (-not $down) { $lp = $lp -bor 0xC0000000 }
    $msg = $down ? 0x0100 : 0x0101  # WM_KEYDOWN / WM_KEYUP
    [Poster]::PostMessageW($hwnd, $msg, [IntPtr]$vk, [IntPtr]$lp) | Out-Null
}

$rect = New-Object Poster+RECT
[Poster]::GetClientRect($hwnd, [ref]$rect) | Out-Null
$cx = [int](($rect.Right - $rect.Left) / 2)
$cy = [int](($rect.Bottom - $rect.Top) / 2)

foreach ($cmd in $Script.Split(";")) {
    $parts = $cmd.Trim().Split(":")
    if ($parts.Count -lt 2) { continue }
    switch ($parts[0]) {
        "k" {
            $kv = $keys[$parts[1]]
            if (-not $kv) { Write-Output "unknown key $($parts[1])"; continue }
            switch ($parts[2]) {
                "down" { KeyMsg $kv[0] $kv[1] $true }
                "up"   { KeyMsg $kv[0] $kv[1] $false }
                "tap"  { KeyMsg $kv[0] $kv[1] $true; Start-Sleep -Milliseconds 50; KeyMsg $kv[0] $kv[1] $false }
            }
        }
        "w" { Start-Sleep -Milliseconds ([int]$parts[1]) }
        "ca" {
            # click absolute: ca:x:y[:left|right]
            $x = [int]$parts[1]; $y = [int]$parts[2]
            $btn = ($parts.Count -ge 4) ? $parts[3] : "left"
            $lp = $x -bor ($y -shl 16)
            [Poster]::PostMessageW($hwnd, 0x0200, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
            Start-Sleep -Milliseconds 60
            if ($btn -eq "right") {
                [Poster]::PostMessageW($hwnd, 0x0204, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
                Start-Sleep -Milliseconds 40
                [Poster]::PostMessageW($hwnd, 0x0205, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
            } else {
                [Poster]::PostMessageW($hwnd, 0x0201, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
                Start-Sleep -Milliseconds 40
                [Poster]::PostMessageW($hwnd, 0x0202, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
            }
        }
        "m" {
            $dx = [int]$parts[1]; $dy = [int]$parts[2]
            $steps = 12
            for ($i = 1; $i -le $steps; $i++) {
                $x = $cx + [int]($dx * $i / $steps); $y = $cy + [int]($dy * $i / $steps)
                $lp = $x -bor ($y -shl 16)
                [Poster]::PostMessageW($hwnd, 0x0200, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null  # WM_MOUSEMOVE
                Start-Sleep -Milliseconds 15
            }
        }
        "c"  {
            $lp = $cx -bor ($cy -shl 16)
            if ($parts[1] -eq "left") { $down = 0x0201; $up = 0x0202 } else { $down = 0x0204; $up = 0x0205 }
            [Poster]::PostMessageW($hwnd, $down, [IntPtr]1, [IntPtr]$lp) | Out-Null
            Start-Sleep -Milliseconds 50
            [Poster]::PostMessageW($hwnd, $up, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
        }
        "cd" {
            $lp = $cx -bor ($cy -shl 16)
            $down = ($parts[1] -eq "left") ? 0x0201 : 0x0204
            [Poster]::PostMessageW($hwnd, $down, [IntPtr]1, [IntPtr]$lp) | Out-Null
        }
        "cu" {
            $lp = $cx -bor ($cy -shl 16)
            $up = ($parts[1] -eq "left") ? 0x0202 : 0x0205
            [Poster]::PostMessageW($hwnd, $up, [IntPtr]::Zero, [IntPtr]$lp) | Out-Null
        }
    }
}
Write-Output "input posted"
