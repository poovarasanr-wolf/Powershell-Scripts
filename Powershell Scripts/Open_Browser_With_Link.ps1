$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 EXAM PORTAL TARGET
$Executable = "chrome.exe"
$ExamURL = "https://vit.ac.in"
# ==============================================================

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Forcing Exam Portal in KIOSK MODE across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ArgumentList $Executable, $ExamURL -ScriptBlock {
                param($appExe, $url)
                
                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName
                if ([string]::IsNullOrWhiteSpace($loggedOnUser)) {
                    return "NO USER LOGGED IN"
                }

                try {
                    # Force close any open browsers so Kiosk mode can take full control
                    Stop-Process -Name chrome -Force -ErrorAction SilentlyContinue
                    
                    Unregister-ScheduledTask -TaskName "SMARTS_ExamLaunch" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

                    # --kiosk forces absolute full screen. --incognito prevents students from using cached data.
                    $taskArgs = "/c start `"`" `"$appExe`" --kiosk --incognito `"$url`""
                    $Action = New-ScheduledTaskAction -Execute "cmd.exe" -Argument $taskArgs
                    
                    $Principal = New-ScheduledTaskPrincipal -UserId $loggedOnUser -LogonType Interactive
                    
                    Register-ScheduledTask -TaskName "SMARTS_ExamLaunch" -Action $Action -Principal $Principal -Force | Out-Null
                    Start-ScheduledTask -TaskName "SMARTS_ExamLaunch"
                    
                    Start-Sleep -Seconds 3
                    Unregister-ScheduledTask -TaskName "SMARTS_ExamLaunch" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                    
                    return "EXAM PORTAL LAUNCHED IN FULL SCREEN ($loggedOnUser)"
                } catch {
                    return "ERROR: $($_.Exception.Message)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -like "EXAM PORTAL*") {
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