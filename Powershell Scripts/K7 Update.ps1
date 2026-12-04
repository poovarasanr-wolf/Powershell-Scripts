$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..71 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Running K7 tray update across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ScriptBlock {
                $Updater = Get-ChildItem -Path "${env:ProgramFiles(x86)}\K7 Computing", "${env:ProgramFiles}\K7 Computing" -Filter "K7TSUpdT.exe" -Recurse -ErrorAction SilentlyContinue |
                    Select-Object -First 1 -ExpandProperty FullName

                if ([string]::IsNullOrWhiteSpace($Updater)) {
                    return "K7 UPDATER NOT FOUND"
                }

                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName

                try {
                    Unregister-ScheduledTask -TaskName "SMARTS_K7TrayUpdate" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

                    $Action = New-ScheduledTaskAction -Execute $Updater

                    if (-not [string]::IsNullOrWhiteSpace($loggedOnUser)) {
                        $Principal = New-ScheduledTaskPrincipal -UserId $loggedOnUser -LogonType Interactive
                        $targetLabel = "USER SESSION ($loggedOnUser)"
                    } else {
                        $Principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
                        $targetLabel = "SYSTEM (No user logged in)"
                    }

                    Register-ScheduledTask -TaskName "SMARTS_K7TrayUpdate" -Action $Action -Principal $Principal -Force | Out-Null
                    Start-ScheduledTask -TaskName "SMARTS_K7TrayUpdate"

                    Start-Sleep -Seconds 3
                    Unregister-ScheduledTask -TaskName "SMARTS_K7TrayUpdate" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

                    return "UPDATE LAUNCHED IN $targetLabel"
                } catch {
                    return "ERROR: $($_.Exception.Message)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -like "UPDATE LAUNCHED*") {
                Write-Host "[$IP] : $status" -ForegroundColor Green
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