$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
Write-Host "Verifying K7 Antivirus Service across all 70 IPs..." -ForegroundColor Cyan

1..70 | ForEach-Object {
    $pcNum = $_
    
    # IP mapping including the fix for AB3-311-01
    if ($pcNum -eq 1) { $ip = "172.16.9.71" } else { $ip = "172.16.9.$pcNum" }
    $pcName = "AB3-311-$("{0:D2}" -f $pcNum)"
    
    # 1. Ping Attempt with 5-Second Double-Check
    $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    if (-not $isOnline) {
        Start-Sleep -Seconds 5
        $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    }

    if (-not $isOnline) {
        Write-Host "$pcName ($ip) : OFFLINE" -ForegroundColor DarkGray
        return
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$ip\admin", $clientAdminPass)
    
    try {
        $status = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            # Find any installed services starting with K7
            $k7Services = Get-Service -Name "K7*" -ErrorAction SilentlyContinue
            
            if (-not $k7Services) {
                return "NOT INSTALLED"
            }

            # Check if at least one core K7 service is actively running
            $runningServices = $k7Services | Where-Object { $_.Status -eq 'Running' }
            
            if ($runningServices) {
                return "RUNNING"
            } else {
                return "STOPPED"
            }
        } -ErrorAction Stop

        if ($status -eq "RUNNING") { 
            Write-Host "$pcName ($ip) : $status" -ForegroundColor Green 
        } elseif ($status -eq "STOPPED") {
            Write-Host "$pcName ($ip) : $status (WARNING: Service installed but not active)" -ForegroundColor Red
        } else { 
            Write-Host "$pcName ($ip) : $status (Missing or failed to install)" -ForegroundColor Yellow 
        }
    } catch { 
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor DarkYellow 
    }
}