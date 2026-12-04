$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "🚨 EMERGENCY ABORT: Broadcasting cancel signal to all PCs simultaneously..." -ForegroundColor Yellow

# ThrottleLimit 75 allows PowerShell to hit all 70 PCs concurrently
Invoke-Command -ComputerName $LabIPs -Credential $Cred -ThrottleLimit 75 -ScriptBlock {
    # Native Windows command to abort a pending shutdown
    $result = shutdown.exe /a 2>&1
    
    if ($LASTEXITCODE -eq 0) {
        return "SHUTDOWN ABORTED SUCCESSFULLY"
    } else {
        return "NO TIMER ACTIVE"
    }
} -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_ -like "*ABORTED*") {
        Write-Host "[$($_.PSComputerName)] : $_" -ForegroundColor Green
    } else {
        Write-Host "[$($_.PSComputerName)] : $_" -ForegroundColor DarkGray
    }
}

Write-Host "ABORT BROADCAST COMPLETE." -ForegroundColor Cyan