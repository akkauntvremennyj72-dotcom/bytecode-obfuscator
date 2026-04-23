# Bytecode Obfuscator - GitHub Remote Loader
# Usage: powershell -ExecutionPolicy Bypass "iex(irm('https://raw.githubusercontent.com/user/repo/main/github_loader.ps1'))"

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public class WinAPI {
    [DllImport("kernel32.dll")]
    public static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, uint dwProcessId);
    
    [DllImport("kernel32.dll")]
    public static extern bool ReadProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, int dwSize, out int lpNumberOfBytesRead);
    
    [DllImport("kernel32.dll")]
    public static extern bool WriteProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, int nSize, out int lpNumberOfBytesWritten);
    
    [DllImport("kernel32.dll")]
    public static extern bool VirtualProtectEx(IntPtr hProcess, IntPtr lpAddress, int dwSize, uint flNewProtect, out uint lpflOldProtect);
    
    [DllImport("kernel32.dll")]
    public static extern bool CloseHandle(IntPtr hObject);
    
    [DllImport("psapi.dll")]
    public static extern bool EnumProcessModules(IntPtr hProcess, IntPtr[] lphModule, int cb, out int lpcbNeeded);
    
    [DllImport("psapi.dll")]
    public static extern int GetModuleFileNameEx(IntPtr hProcess, IntPtr hModule, System.Text.StringBuilder lpBaseName, int nSize);
    
    public const uint PROCESS_ALL = 0x1F0FFF;
    public const uint PAGE_EXECUTE_READWRITE = 0x40;
}
"@

$PATTERN_1 = 524294      # 0x80006
$PATTERN_2 = 4242546329  # 0xFCE01E99

function Show-Banner {
    Clear-Host
    Write-Host ""
    Write-Host "  ██████╗ ██╗   ██╗████████╗███████╗ ██████╗ ██████╗ ██████╗ ███████╗" -ForegroundColor Cyan
    Write-Host "  ██╔══██╗╚██╗ ██╔╝╚══██╔══╝██╔════╝██╔════╝██╔═══██╗██╔══██╗██╔════╝" -ForegroundColor Cyan
    Write-Host "  ██████╔╝ ╚████╔╝    ██║   █████╗  ██║     ██║   ██║██║  ██║█████╗  " -ForegroundColor Cyan
    Write-Host "  ██╔══██╗  ╚██╔╝     ██║   ██╔══╝  ██║     ██║   ██║██║  ██║██╔══╝  " -ForegroundColor Cyan
    Write-Host "  ██████╔╝   ██║      ██║   ███████╗╚██████╗╚██████╔╝██████╔╝███████╗" -ForegroundColor Cyan
    Write-Host "  ╚═════╝    ╚═╝      ╚═╝   ╚══════╝ ╚═════╝ ╚═════╝ ╚═════╝ ╚══════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "                    OBFUSCATOR v2.0 - Remote Edition" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "  Patterns: 0x$($PATTERN_1.ToString('X')), 0x$($PATTERN_2.ToString('X'))" -ForegroundColor White
    Write-Host "  Target: javaw.exe memory (auto-selects heaviest process)" -ForegroundColor White
    Write-Host ""
}

function Test-AdminRights {
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($currentUser)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Find-HeaviestJavaw {
    $processes = Get-Process -Name "javaw" -ErrorAction SilentlyContinue
    
    if ($processes.Count -eq 0) {
        Write-Host "  [-] No javaw.exe processes found!" -ForegroundColor Red
        Write-Host "  [-] Start a Java application first." -ForegroundColor Red
        return $null
    }
    
    $targetProcess = $processes | Sort-Object WorkingSet64 -Descending | Select-Object -First 1
    
    Write-Host "  [+] Found $($processes.Count) javaw.exe process(es)" -ForegroundColor Green
    
    if ($processes.Count -gt 1) {
        Write-Host "  [*] Multiple processes found:" -ForegroundColor Yellow
        foreach ($proc in $processes | Sort-Object WorkingSet64 -Descending) {
            $ramMB = [math]::Round($proc.WorkingSet64 / 1MB, 1)
            $marker = if ($proc.Id -eq $targetProcess.Id) { " <- SELECTED" } else { "" }
            Write-Host "    PID: $($proc.Id) | RAM: $ramMB MB$marker" -ForegroundColor $(if($marker){"Green"}else{"Gray"})
        }
    }
    
    return $targetProcess
}

function Patch-JavawMemory {
    param($targetProcess)
    
    $processId = $targetProcess.Id
    $ramMB = [math]::Round($targetProcess.WorkingSet64 / 1MB, 1)
    
    Write-Host ""
    Write-Host "  [+] Target: PID $processId (RAM: $ramMB MB)" -ForegroundColor Green
    Write-Host "  [*] Opening process..." -ForegroundColor Yellow
    
    $hProcess = [WinAPI]::OpenProcess([WinAPI]::PROCESS_ALL, $false, $processId)
    if ($hProcess -eq [IntPtr]::Zero) {
        Write-Host "  [-] Cannot open process (Administrator rights required)" -ForegroundColor Red
        return $false
    }
    
    try {
        Write-Host "  [*] Enumerating modules..." -ForegroundColor Yellow
        
        $modules = New-Object IntPtr[] 1024
        $needed = 0
        
        if ([WinAPI]::EnumProcessModules($hProcess, $modules, $modules.Length * [IntPtr]::Size, [ref]$needed)) {
            $count = $needed / [IntPtr]::Size
            
            for ($i = 0; $i -lt $count; $i++) {
                $sb = New-Object System.Text.StringBuilder 260
                if ([WinAPI]::GetModuleFileNameEx($hProcess, $modules[$i], $sb, $sb.Capacity)) {
                    if ($sb.ToString().ToLower().Contains("jvm.dll")) {
                        Write-Host "  [+] Found jvm.dll at 0x$($modules[$i].ToString('X'))" -ForegroundColor Green
                        
                        $baseAddr = $modules[$i].ToInt64()
                        $size = 0x2000000  # 32MB scan
                        $patchCount = 0
                        
                        Write-Host "  [*] Scanning memory for patterns..." -ForegroundColor Yellow
                        
                        for ($offset = 0; $offset -lt $size; $offset += 0x10000) {
                            $buffer = New-Object byte[] 0x10000
                            $bytesRead = 0
                            $addr = [IntPtr]::new($baseAddr + $offset)
                            
                            if ([WinAPI]::ReadProcessMemory($hProcess, $addr, $buffer, $buffer.Length, [ref]$bytesRead)) {
                                for ($j = 0; $j -le $buffer.Length - 4; $j += 4) {
                                    $value = [BitConverter]::ToUInt32($buffer, $j)
                                    
                                    if ($value -eq $PATTERN_1 -or $value -eq $PATTERN_2) {
                                        $newValue = Get-Random -Min 0x10000000 -Max 0x7FFFFFFF
                                        $newBytes = [BitConverter]::GetBytes($newValue)
                                        $patchAddr = [IntPtr]::new($baseAddr + $offset + $j)
                                        
                                        $oldProtect = 0
                                        if ([WinAPI]::VirtualProtectEx($hProcess, $patchAddr, 4, [WinAPI]::PAGE_EXECUTE_READWRITE, [ref]$oldProtect)) {
                                            $written = 0
                                            if ([WinAPI]::WriteProcessMemory($hProcess, $patchAddr, $newBytes, 4, [ref]$written)) {
                                                Write-Host "  [+] Patch 0x$($patchAddr.ToString('X')): 0x$($value.ToString('X')) -> 0x$($newValue.ToString('X'))" -ForegroundColor Green
                                                $patchCount++
                                            }
                                            [WinAPI]::VirtualProtectEx($hProcess, $patchAddr, 4, $oldProtect, [ref]$oldProtect)
                                        }
                                    }
                                }
                            }
                        }
                        
                        Write-Host ""
                        if ($patchCount -gt 0) {
                            Write-Host "  === SUCCESS! ===" -ForegroundColor Green
                            Write-Host "  Patched $patchCount patterns in memory" -ForegroundColor Green
                            Write-Host "  InjGen should no longer detect patterns!" -ForegroundColor Cyan
                        } else {
                            Write-Host "  [-] No patterns found in memory" -ForegroundColor Yellow
                            Write-Host "  [-] Patterns may already be obfuscated" -ForegroundColor Yellow
                        }
                        return $true
                    }
                }
            }
        }
        
        Write-Host "  [-] jvm.dll not found in process" -ForegroundColor Red
        return $false
    }
    finally {
        [WinAPI]::CloseHandle($hProcess)
    }
}

# Main execution
Show-Banner

if (-not (Test-AdminRights)) {
    Write-Host "  [!] Administrator rights required!" -ForegroundColor Red
    Write-Host "  [!] Restart PowerShell as Administrator and try again." -ForegroundColor Red
    Write-Host ""
    Write-Host "  Press Enter to exit..." -ForegroundColor Yellow
    Read-Host
    return
}

Write-Host "  [+] Running as Administrator - Good!" -ForegroundColor Green
Write-Host ""

$targetProcess = Find-HeaviestJavaw
if ($targetProcess -eq $null) {
    Write-Host ""
    Write-Host "  Press Enter to exit..." -ForegroundColor Yellow
    Read-Host
    return
}

$success = Patch-JavawMemory $targetProcess

Write-Host ""
if ($success) {
    Write-Host "  [*] Patching completed successfully!" -ForegroundColor Green
} else {
    Write-Host "  [*] Patching failed or no changes made." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "  Press Enter to exit..." -ForegroundColor Yellow
Read-Host