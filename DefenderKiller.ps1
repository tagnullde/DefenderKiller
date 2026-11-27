Hier das Script mit allen `Write-Host`-Ausgaben und Kommentaren auf Englisch. Logik und Befehle unverändert.

```powershell
# =======================
# Defender Restore / Cleanup
# =======================
# Reverts driver, UAC, Tamper Protection and Realtime Protection changes
# and removes the artifacts left by the killer script.

$advRunDir  = "C:\ProgramData\AdvancedRun"
$advRunPath = Join-Path $advRunDir "AdvancedRun.exe"

function Invoke-ElevatedCommand {
    param([Parameter(Mandatory=$true)][string]$Command)
    if (-not (Test-Path $advRunPath)) {
        Write-Host "[!] AdvancedRun not found at $advRunPath. Falling back to direct call (only effective as SYSTEM)."
        powershell.exe -ExecutionPolicy Bypass -Command $Command
        return
    }
    $arguments = '/RunAs 8 /RunMode 4 /CommandLine "' + $Command + '" /Run'
    Start-Process -FilePath $advRunPath -ArgumentList $arguments -Wait
}

function Get-WdDriversPath {
    foreach ($path in @("$env:windir\System32\drivers","$env:windir\System32\drivers\wd")) {
        if ((Test-Path (Join-Path $path "WdFilter.sys")) -and (Test-Path (Join-Path $path "WdNisDrv.sys"))) {
            return $path
        }
    }
    return $null
}

# =======================
# Step 1: Swap drivers back
# =======================
# The swap is its own inverse: the same triple rename reverts it.
Write-Host "=== Step 1: Swap WdFilter / WdNisDrv back ==="
$driversDir = Get-WdDriversPath
if ($driversDir) {
    $fileWdFilter = Join-Path $driversDir "WdFilter.sys"
    $fileWdNisDrv = Join-Path $driversDir "WdNisDrv.sys"
    $cmd = "Rename-Item -Path '$fileWdFilter' -NewName 'WdFilter_tmp.sys' -Force; " +
           "Rename-Item -Path '$fileWdNisDrv' -NewName 'WdFilter.sys' -Force; " +
           "Rename-Item -Path '$driversDir\WdFilter_tmp.sys' -NewName 'WdNisDrv.sys' -Force; exit"
    Invoke-ElevatedCommand -Command $cmd
    Write-Host "[*] Driver names swapped back."
} else {
    Write-Host "[!] Driver path not found. Driver restore skipped, check manually."
}

# =======================
# Step 2: Restore Tamper Protection
# =======================
Write-Host "=== Step 2: Re-enable Tamper Protection ==="
$bakFeatures = "C:\ProgramData\bak_features.reg"
if (Test-Path $bakFeatures) {
    Write-Host "[*] Restoring Features key from backup: $bakFeatures"
    Invoke-ElevatedCommand -Command "reg import '$bakFeatures'; exit"
} else {
    Write-Host "[!] No Features backup found. Setting TamperProtection hard to 5."
    $cmd = "Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Features' -Name 'TamperProtection' -Value 5 -Force; " +
           "Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Features' -Name 'TamperProtectionSource' -Value 2 -Force; exit"
    Invoke-ElevatedCommand -Command $cmd
    Write-Host "[!] TamperProtectionSource set to 2 (local). May differ under MDE/Intune management, verify after policy sync."
}

# =======================
# Step 3: Remove Realtime Protection policy
# =======================
Write-Host "=== Step 3: Remove DisableRealtimeMonitoring ==="
$rtpPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"
$bakPolicies = "C:\ProgramData\bak_policies.reg"
if (Test-Path $bakPolicies) {
    Write-Host "[*] Policies key was backed up. Removing the value added by the script first."
}
if (Test-Path $rtpPath) {
    Remove-ItemProperty -Path $rtpPath -Name 'DisableRealtimeMonitoring' -Force -ErrorAction SilentlyContinue
    # If the policy path was created by the killer script and is now empty, remove it entirely.
    $remaining = (Get-Item $rtpPath).Property
    if (-not $remaining) {
        Remove-Item -Path $rtpPath -Force -ErrorAction SilentlyContinue
        Write-Host "[*] Removed empty policy key."
    } else {
        Write-Host "[*] DisableRealtimeMonitoring removed, remaining policy values kept."
    }
} else {
    Write-Host "[*] Policy path no longer exists, nothing to do."
}

# =======================
# Step 4: Restore UAC
# =======================
Write-Host "=== Step 4: Re-enable UAC (EnableLUA=1) ==="
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLUA' -Value 1 -Force
Write-Host "[*] EnableLUA=1 set. Only takes effect again after reboot."

# =======================
# Step 5: Remove artifacts
# =======================
Write-Host "=== Step 5: Clean up artifacts ==="
Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Name 'DefenderKiller' -Force -ErrorAction SilentlyContinue
Remove-Item "$env:TEMP\DriverSwapCompleted.txt" -Force -ErrorAction SilentlyContinue
Remove-Item $advRunDir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "[*] RunOnce key, flag file and AdvancedRun directory removed."

# =======================
# Step 6: Verification
# =======================
Write-Host "=== Step 6: Verification ==="
Write-Host "[*] A reboot is required for the driver rename and EnableLUA to take effect."
Write-Host "    After the reboot, check:"
Write-Host ""
Write-Host '    Get-MpComputerStatus | Select RealTimeProtectionEnabled, IsTamperProtected, AMRunningMode'
Write-Host '    reg query "HKLM\SOFTWARE\Microsoft\Windows Defender\Features" /v TamperProtection'
Write-Host '    Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name EnableLUA'

Write-Host ""
Write-Host "[*] Restore run complete. Reboot the host now."
```
