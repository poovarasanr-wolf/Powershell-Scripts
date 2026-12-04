# ==============================================================================
# 1. DEPLOYMENT CONFIGURATION (CHANGE THESE SETTINGS FOR ANY FUTURE COPIES)
# ==============================================================================

# --- TARGET PCs ---
$targetPCs = 4..4 | ForEach-Object { "AB3-311-{0:D2}" -f $_ }

# --- PATHS (Source must be a folder, not a single file) ---
$sourcePath       = "C:\Users\Shared Folder\VirtualBox VMs"
$clientTargetPath = "C:\Users\student\VirtualBox VMs"

# --- DASHBOARD PROGRESS BAR ---
$expectedGB = 37.3
$batchSize  = 10

# --- MAIN ADMIN PC CREDENTIALS (SOURCE) ---
$adminIP   = "172.16.9.77"
$adminUser = "smarts"
$adminPass = "pm@4606"

# --- CLIENT PC WINRM CREDENTIALS (TARGET) ---
$clientUser = "admin"
$clientPass = "smarts"

# ==============================================================================
# END OF CONFIGURATION - DO NOT MODIFY BELOW THIS LINE
# ==============================================================================

$clientAdminSecure = ConvertTo-SecureString $clientPass -AsPlainText -Force
$adminAuthUser = "$adminIP\$adminUser" 

if (-not (Test-Path $sourcePath)) {
    Write-Host "Source folder not found on Admin PC: $sourcePath" -ForegroundColor Red
    return
}

# 1. Open Firewall & Reset SMB Share
Get-NetConnectionProfile | Set-NetConnectionProfile -NetworkCategory Private -ErrorAction SilentlyContinue
Enable-NetFirewallRule -DisplayGroup "File and Printer Sharing" -ErrorAction SilentlyContinue
Remove-SmbShare -Name "UniversalShare" -Force -ErrorAction SilentlyContinue
cmd.exe /c "icacls `"$sourcePath`" /grant Everyone:(OI)(CI)RX /T /C /Q >nul 2>&1"
New-SmbShare -Name "UniversalShare" -Path $sourcePath -ReadAccess "Everyone" -ErrorAction Stop | Out-Null

# 2. Build the Queue
$pcQueue = [System.Collections.Generic.Queue[string]]::new()
$completedStatus = @{}

Write-Host "Pinging target PCs to build the queue..." -ForegroundColor Cyan
foreach ($pc in $targetPCs) {
    if ($pc -eq $env:COMPUTERNAME) { continue }
    if (Test-Connection -ComputerName $pc -Count 1 -Quiet) {
        $pcQueue.Enqueue($pc)
    } else {
        $completedStatus[$pc] = "OFFLINE"
    }
}

$activeJobs = @{} 

# 3. Process the Queue
while ($pcQueue.Count -gt 0 -or $activeJobs.Count -gt 0) {
    
    while ($activeJobs.Count -lt $batchSize -and $pcQueue.Count -gt 0) {
        $nextPc = $pcQueue.Dequeue()
        $localCred = New-Object System.Management.Automation.PSCredential ("$nextPc\$clientUser", $clientAdminSecure)
        
        $job = Invoke-Command -ComputerName $nextPc -Credential $localCred -AsJob -ScriptBlock {
            param($aIP, $aUser, $aPass, $dest)
            
            if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
            
            # Authenticate and map drive
            cmd.exe /c "net use \\$aIP\UniversalShare /delete /y >nul 2>&1"
            cmd.exe /c "net use \\$aIP\UniversalShare `"$aPass`" /USER:`"$aUser`" >nul 2>&1"
            
            # /IS (Include Same) /IT (Include Tweaked) forcefully overwrites existing files
            cmd.exe /c "robocopy `"\\$aIP\UniversalShare`" `"$dest`" /E /IS /IT /J /R:1 /W:1 /NP /NFL /NDL >nul 2>&1"
            $roboExit = $LASTEXITCODE
            
            cmd.exe /c "net use \\$aIP\UniversalShare /delete /y >nul 2>&1"
            
            if ($roboExit -lt 8) { return "COPY COMPLETE" } else { return "FAILED (Robocopy Error $roboExit)" }
        } -ArgumentList $adminIP, $adminAuthUser, $adminPass, $clientTargetPath
        
        $activeJobs[$job.Id] = @{ Job = $job; PC = $nextPc }
    }

    # 4. Render Live Dashboard
    Clear-Host
    Write-Host "=====================================================" -ForegroundColor Cyan
    Write-Host "       UNIVERSAL FILE DEPLOYMENT DASHBOARD" -ForegroundColor Cyan
    Write-Host "=====================================================" -ForegroundColor Cyan
    Write-Host "Queue Remaining : $($pcQueue.Count) PCs"
    Write-Host "Active Transfers: $($activeJobs.Count) PCs (Batch Limit: $batchSize)"
    Write-Host "Target Size     : ~$expectedGB GB per PC`n" -ForegroundColor Gray

    $toRemove = @()

    foreach ($key in $activeJobs.Keys) {
        $jobInfo = $activeJobs[$key]
        $job = $jobInfo.Job
        $pc = $jobInfo.PC

        if ($job.State -eq 'Running') {
            $localCred = New-Object System.Management.Automation.PSCredential ("$pc\$clientUser", $clientAdminSecure)
            try {
                $sizeBytes = Invoke-Command -ComputerName $pc -Credential $localCred -ScriptBlock {
                    param($dest)
                    if (Test-Path $dest) { (Get-ChildItem $dest -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum } else { 0 }
                } -ArgumentList $clientTargetPath -ErrorAction SilentlyContinue

                if ($null -ne $sizeBytes) {
                    $copiedGB = [math]::Round($sizeBytes / 1GB, 2)
                    $percent = [math]::Round(($copiedGB / $expectedGB) * 100, 1)
                    if ($percent -gt 100) { $percent = 100 }
                    
                    $barCount = [math]::Floor($percent / 5)
                    $bar = "[" + ("#" * $barCount) + ("-" * (20 - $barCount)) + "]"
                    
                    # Because files are being overwritten, the folder might already be at 100% size while copying
                    if ($percent -ge 100) {
                        Write-Host "$pc : $bar $copiedGB GB (Overwriting/Finalizing...)" -ForegroundColor Yellow
                    } else {
                        Write-Host "$pc : $bar $copiedGB GB ($percent %)" -ForegroundColor Yellow
                    }
                } else {
                    Write-Host "$pc : [--------------------] Connecting..." -ForegroundColor DarkGray
                }
            } catch {
                Write-Host "$pc : [ERROR] Unreachable during copy" -ForegroundColor Red
            }
        } else {
            $result = Receive-Job -Job $job -ErrorAction SilentlyContinue
            if (-not $result) { $result = $job.State }
            $completedStatus[$pc] = $result
            $toRemove += $key
        }
    }

    foreach ($key in $toRemove) { $activeJobs.Remove($key) }

    Write-Host "`nRefreshing in 5 seconds... (Do not close this window)" -ForegroundColor DarkGray
    Start-Sleep -Seconds 5
}

# 5. Cleanup Share
Remove-SmbShare -Name "UniversalShare" -Force -ErrorAction SilentlyContinue
cmd.exe /c "icacls `"$sourcePath`" /remove Everyone /T /C /Q >nul 2>&1"

Clear-Host
Write-Host "=====================================================" -ForegroundColor Green
Write-Host "             ALL TRANSFERS FINISHED" -ForegroundColor Green
Write-Host "=====================================================`n" -ForegroundColor Green

$completedStatus.GetEnumerator() | Sort-Object Name | ForEach-Object {
    $color = if ($_.Value -eq "COPY COMPLETE") { "Green" } elseif ($_.Value -eq "OFFLINE") { "DarkGray" } else { "Red" }
    Write-Host "$($_.Name) : $($_.Value)" -ForegroundColor $color
}