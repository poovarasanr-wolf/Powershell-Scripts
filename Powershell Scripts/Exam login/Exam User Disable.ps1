$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
Write-Host "Disabling 'Exam' local account across all 70 client PCs..." -ForegroundColor Cyan

1..70 | ForEach-Object {
    $pcNum = $_
    if ($pcNum -eq 1) { $ip = "172.16.9.71" } else { $ip = "172.16.9.$pcNum" }
    $pcName = "AB3-311-$("{0:D2}" -f $pcNum)"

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
        $result = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            $acct = Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq "Exam" } | Select-Object -First 1
            if (-not $acct) {
                return "NOT_FOUND"
            }

            if (-not $acct.Enabled) {
                return "ALREADY_DISABLED ($($acct.Name))"
            }

            Disable-LocalUser -InputObject $acct -ErrorAction Stop
            return "DISABLED ($($acct.Name))"
        } -ErrorAction Stop

        if ($result -eq "NOT_FOUND") {
            Write-Host "$pcName ($ip) : 'Exam' account not found" -ForegroundColor DarkYellow
        } elseif ($result -like "ALREADY_DISABLED*") {
            Write-Host "$pcName ($ip) : $result" -ForegroundColor Yellow
        } else {
            Write-Host "$pcName ($ip) : $result" -ForegroundColor Green
        }
    } catch {
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}