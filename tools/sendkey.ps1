# sendkey.ps1 <vkHex> — аппаратная клавиша через SendInput (0x1B = Escape)
param([string]$Vk = "0x1B")
$src = @"
using System;
using System.Runtime.InteropServices;
public class HK {
    [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] p, int cb);
    [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr extra; }
}
"@
Add-Type -TypeDefinition $src
$vk = [int]$Vk
$down = New-Object HK+INPUT; $down.type = 1; $down.ki.wVk = $vk
$up = New-Object HK+INPUT; $up.type = 1; $up.ki.wVk = $vk; $up.ki.dwFlags = 0x0002
[HK]::SendInput(1, @($down), [System.Runtime.InteropServices.Marshal]::SizeOf($down)) | Out-Null
Start-Sleep -Milliseconds 60
[HK]::SendInput(1, @($up), [System.Runtime.InteropServices.Marshal]::SizeOf($up)) | Out-Null
Write-Output "key $Vk sent"
