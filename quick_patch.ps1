# Quick Bytecode Obfuscator - Minimal Version
# Usage: powershell -ExecutionPolicy Bypass "iex(irm('https://raw.githubusercontent.com/user/repo/main/quick_patch.ps1'))"

Add-Type -TypeDefinition @"
using System;using System.Runtime.InteropServices;
public class W{[DllImport("kernel32.dll")]public static extern IntPtr OpenProcess(uint a,bool b,uint c);[DllImport("kernel32.dll")]public static extern bool ReadProcessMemory(IntPtr a,IntPtr b,byte[] c,int d,out int e);[DllImport("kernel32.dll")]public static extern bool WriteProcessMemory(IntPtr a,IntPtr b,byte[] c,int d,out int e);[DllImport("kernel32.dll")]public static extern bool VirtualProtectEx(IntPtr a,IntPtr b,int c,uint d,out uint e);[DllImport("kernel32.dll")]public static extern bool CloseHandle(IntPtr a);[DllImport("psapi.dll")]public static extern bool EnumProcessModules(IntPtr a,IntPtr[] b,int c,out int d);[DllImport("psapi.dll")]public static extern int GetModuleFileNameEx(IntPtr a,IntPtr b,System.Text.StringBuilder c,int d);public const uint P=0x1F0FFF;public const uint E=0x40;}
"@

$P1=524294;$P2=4242546329;Write-Host "Bytecode Obfuscator - Quick Patch" -F Cyan
$procs=Get-Process javaw -EA 0;if(!$procs){Write-Host "No javaw.exe found" -F Red;return}
$t=$procs|sort WorkingSet64 -Desc|select -First 1;$pid=$t.Id;$ram=[math]::Round($t.WorkingSet64/1MB,1)
Write-Host "Target: PID $pid (RAM: $ram MB)" -F Green;$h=[W]::OpenProcess([W]::P,$false,$pid)
if($h -eq 0){Write-Host "Need Admin rights" -F Red;return}
$mods=New-Object IntPtr[] 1024;$n=0;$pc=0
if([W]::EnumProcessModules($h,$mods,$mods.Length*8,[ref]$n)){
for($i=0;$i -lt $n/8;$i++){$sb=New-Object Text.StringBuilder 260
if([W]::GetModuleFileNameEx($h,$mods[$i],$sb,260) -and $sb.ToString() -match "jvm\.dll"){
$ba=$mods[$i].ToInt64();Write-Host "Found jvm.dll at 0x$($ba.ToString('X'))" -F Green
for($o=0;$o -lt 0x2000000;$o+=0x10000){$buf=New-Object byte[] 0x10000;$br=0
if([W]::ReadProcessMemory($h,[IntPtr]::new($ba+$o),$buf,0x10000,[ref]$br)){
for($j=0;$j -le $buf.Length-4;$j+=4){$v=[BitConverter]::ToUInt32($buf,$j)
if($v -eq $P1 -or $v -eq $P2){$nv=Get-Random -Min 0x10000000 -Max 0x7FFFFFFF
$nb=[BitConverter]::GetBytes($nv);$pa=[IntPtr]::new($ba+$o+$j);$op=0
if([W]::VirtualProtectEx($h,$pa,4,[W]::E,[ref]$op)){$w=0
if([W]::WriteProcessMemory($h,$pa,$nb,4,[ref]$w)){Write-Host "Patch 0x$($pa.ToString('X')): 0x$($v.ToString('X')) -> 0x$($nv.ToString('X'))" -F Green;$pc++}
[W]::VirtualProtectEx($h,$pa,4,$op,[ref]$op)}}}}}break}}}
[W]::CloseHandle($h);Write-Host "Patched $pc patterns" -F $(if($pc -gt 0){"Green"}else{"Yellow"})