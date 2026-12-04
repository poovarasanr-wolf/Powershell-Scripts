$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Locking Windows screens across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ScriptBlock {
                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName
                if ([string]::IsNullOrWhiteSpace($loggedOnUser)) {
                    return "NO USER LOGGED IN (Already at login screen)"
                }

                try {
                    Unregister-ScheduledTask -TaskName "SMARTS_RemoteLock" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

                    # The native Windows command to instantly lock the workstation
                    $taskArgs = "/c rundll32.exe user32.dll,LockWorkStation"
                    $Action = New-ScheduledTaskAction -Execute "cmd.exe" -Argument $taskArgs
                    
                    $Principal = New-ScheduledTaskPrincipal -UserId $loggedOnUser -LogonType Interactive
                    
                    Register-ScheduledTask -TaskName "SMARTS_RemoteLock" -Action $Action -Principal $Principal -Force | Out-Null
                    Start-ScheduledTask -TaskName "SMARTS_RemoteLock"
                    
                    Start-Sleep -Seconds 2
                    Unregister-ScheduledTask -TaskName "SMARTS_RemoteLock" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                    
                    return "SCREEN LOCKED SUCCESSFULLY ($loggedOnUser)"
                } catch {
                    return "ERROR: $($_.Exception.Message)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -like "SCREEN LOCKED*") {
                Write-Host "[$IP] : $status" -ForegroundColor Green
            } elseif ($status -like "NO USER*") {
                Write-Host "[$IP] : $status" -ForegroundColor DarkGray
            } else {
                Write-Host "[$IP] : $status" -ForegroundColor Yellow
            }
            
        } catch {
            Write-Host "[$IP] : WINRM ERROR ($($_.Exception.Message))" -ForegroundColor Red
        }
    } else {
        Write-Host "[$IP] : OFFLINE" -ForegroundColor DarkGray
    }
}