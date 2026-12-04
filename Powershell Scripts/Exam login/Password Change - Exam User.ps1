$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$newExamPass     = ConvertTo-SecureString "exam@311" -AsPlainText -Force
Write-Host "Setting 'exam' account password to 'exam@311' across all 70 client PCs..." -ForegroundColor Cyan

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
        $result = Invoke-Command -ComputerName $ip -Credential $localCred -ArgumentList $newExamPass -ScriptBlock {
            param($secPass)
            $acct = Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq "exam" }
            if (-not $acct) {
                return "NOT_FOUND"
            }
            Set-LocalUser -InputObject $acct -Password $secPass -ErrorAction Stop
            return "UPDATED ($($acct.Name))"
        } -ErrorAction Stop

        if ($result -eq "NOT_FOUND") {
            Write-Host "$pcName ($ip) : 'exam' account not found" -ForegroundColor DarkYellow
        } else {
            Write-Host "$pcName ($ip) : Password set to 'exam@311' -> $result" -ForegroundColor Green
        }
    } catch {
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}