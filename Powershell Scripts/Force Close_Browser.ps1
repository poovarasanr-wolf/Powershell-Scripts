$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 TARGET APPLICATION TO CLOSE
$ProcessName = "chrome"
# ==============================================================

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Force closing '$ProcessName' across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ArgumentList $ProcessName -ScriptBlock {
                param($targetProcess)
                
                # Check if the program is actually running first
                $running = Get-Process -Name $targetProcess -ErrorAction SilentlyContinue
                
                if ($running) {
                    try {
                        Stop-Process -Name $targetProcess -Force -ErrorAction Stop
                        return "CLOSED SUCCESSFULLY"
                    } catch {
                        return "FAILED TO CLOSE ($($_.Exception.Message))"
                    }
                } else {
                    return "NOT RUNNING (Already closed)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -eq "CLOSED SUCCESSFULLY") {
                Write-Host "[$IP] : $status" -ForegroundColor Green
            } elseif ($status -like "NOT RUNNING*") {
                Write-Host "[$IP] : $status" -ForegroundColor DarkGray
            } else {
                Write-Host "[$IP] : $status" -ForegroundColor Red
            }
            
        } catch {
            Write-Host "[$IP] : WINRM ERROR ($($_.Exception.Message))" -ForegroundColor Red
        }
    } else {
        Write-Host "[$IP] : OFFLINE" -ForegroundColor DarkGray
    }
}