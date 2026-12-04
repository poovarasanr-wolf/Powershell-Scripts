# 1. Credentials
$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# 2. Target IP Ranges (217-222 and 224-229)
$LabIPs = @()
2..71 | ForEach-Object { $LabIPs += "172.16.9.$_" }

Write-Host "Checking online lab IPs..." -ForegroundColor Yellow
$OnlineIPs = @()
$OfflineIPs = @()

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        $OnlineIPs += $IP
    } else {
        $OfflineIPs += $IP
    }
}

$LocalMsiFolder = "D:\FTP\Lab Software\K7 Lab package\K7_MSI"

if ($OnlineIPs.Count -gt 0) {
    Write-Host "`nDeploying Activated K7 Enterprise to $($OnlineIPs.Count) machines..." -ForegroundColor Cyan

    foreach ($IP in $OnlineIPs) {
        Write-Host "Processing $IP..." -ForegroundColor DarkCyan
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            Invoke-Command -Session $Session -ScriptBlock {
                New-Item -Path "C:\Windows\Temp\K7_MSI" -ItemType Directory -Force | Out-Null
                Stop-Process -Name "ClientSetup", "K7TSStart", "msiexec" -Force -ErrorAction SilentlyContinue
            }

            Copy-Item -Path "$LocalMsiFolder\*" -Destination "C:\Windows\Temp\K7_MSI\" -ToSession $Session -Recurse -Force

            Invoke-Command -Session $Session -ScriptBlock {
                $WorkDir = "C:\Windows\Temp\K7_MSI"
                $IniPath = "$WorkDir\K7Control.ini"

                if (Test-Path $IniPath) {
                    $IniContent = Get-Content $IniPath
                    $IniContent = $IniContent -replace "reboot=1", "reboot=0"
                    $IniContent = $IniContent -replace "installmode=2", "installmode=1"
                    Set-Content -Path $IniPath -Value $IniContent -Force
                }

                $Action = New-ScheduledTaskAction -Execute "$WorkDir\ClientSetup.exe" -Argument "/silent /nureboot" -WorkingDirectory $WorkDir
                $Principal = New-ScheduledTaskPrincipal -UserId "NT AUTHORITY\SYSTEM" -LogonType ServiceAccount -RunLevel Highest
                Register-ScheduledTask -TaskName "K7_Enterprise_Silent" -Action $Action -Principal $Principal -Force | Out-Null

                Start-ScheduledTask -TaskName "K7_Enterprise_Silent"
                
                $Timeout = 300
                $Elapsed = 0
                Start-Sleep -Seconds 10
                while ((Get-Process -Name "ClientSetup", "K7TSStart" -ErrorAction SilentlyContinue) -and ($Elapsed -lt $Timeout)) {
                    Start-Sleep -Seconds 5
                    $Elapsed += 5
                }

                Unregister-ScheduledTask -TaskName "K7_Enterprise_Silent" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                Write-Output "[$env:COMPUTERNAME] Installation completed successfully."
            }

            Remove-PSSession $Session
            Write-Host "[$IP] Success!" -ForegroundColor Green
        }
        catch {
            Write-Host "[$IP] Failed: $_" -ForegroundColor Red
            $OfflineIPs += $IP
        }
    }
}

Write-Host "`n=== DEPLOYMENT SUMMARY ===" -ForegroundColor White
Write-Host "Successful: $($OnlineIPs.Count - ($OfflineIPs.Count - [Math]::Max(0, $OfflineIPs.Count - $LabIPs.Count)))" -ForegroundColor Green
Write-Host "Offline / Failed: $($OfflineIPs.Count)" -ForegroundColor Red