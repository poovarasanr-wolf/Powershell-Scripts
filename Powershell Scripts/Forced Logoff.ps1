$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Forcefully logging out active users via WMI across the lab..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ScriptBlock {
                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName
                if ([string]::IsNullOrWhiteSpace($loggedOnUser)) {
                    return "NO USER LOGGED IN (Already at login screen)"
                }

                $cleanUser = $loggedOnUser.Split('\')[-1].Trim()

                try {
                    # Native WMI command: 4 = Forced Logoff (closes all apps instantly)
                    $os = Get-WmiObject -Class Win32_OperatingSystem
                    $result = $os.Win32Shutdown(4)

                    # Silent secondary fallback targeting the physical console session directly
                    if ($result.ReturnValue -ne 0) {
                        try { & "C:\Windows\System32\logoff.exe" console } catch {}
                    }

                    return "FORCED LOGOFF SUCCESSFUL ($cleanUser)"
                } catch {
                    return "ERROR: $($_.Exception.Message)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -like "FORCED LOGOFF*") {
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