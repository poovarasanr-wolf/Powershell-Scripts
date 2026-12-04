$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force

Write-Host "`n=== Student Account Mode Toggle (AB3-311-01 to AB3-311-70) ===" -ForegroundColor Cyan
Write-Host "  [1] ENABLE  Student account" -ForegroundColor Green
Write-Host "  [2] DISABLE Student account" -ForegroundColor Red

$choice = ""
while ($choice -notin @("1", "2")) {
    $choice = (Read-Host "Enter 1 to ENABLE or 2 to DISABLE").Trim()
}

$action = if ($choice -eq "1") { "ENABLE" } else { "DISABLE" }
$confirm = (Read-Host "Type YES to $action the 'Student' account across all 70 client PCs").Trim()

if ($confirm -ne "YES") {
    Write-Host "Cancelled. No changes were made." -ForegroundColor Yellow
    return
}

Write-Host "`nRunning $action for 'Student' account across all 70 client PCs..." -ForegroundColor Cyan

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
        $result = Invoke-Command -ComputerName $ip -Credential $localCred -ArgumentList $action -ScriptBlock {
            param($mode)

            $acct = Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq "Student" } | Select-Object -First 1
            if (-not $acct) {
                return "NOT_FOUND"
            }

            if ($mode -eq "ENABLE") {
                if ($acct.Enabled) {
                    return "ALREADY_ENABLED ($($acct.Name))"
                }
                Enable-LocalUser -InputObject $acct -ErrorAction Stop
                return "ENABLED ($($acct.Name))"
            } else {
                if (-not $acct.Enabled) {
                    return "ALREADY_DISABLED ($($acct.Name))"
                }
                Disable-LocalUser -InputObject $acct -ErrorAction Stop
                return "DISABLED ($($acct.Name))"
            }
        } -ErrorAction Stop

        if ($result -eq "NOT_FOUND") {
            Write-Host "$pcName ($ip) : 'Student' account not found" -ForegroundColor DarkYellow
        } elseif ($result -like "ALREADY_*") {
            Write-Host "$pcName ($ip) : $result" -ForegroundColor Yellow
        } else {
            Write-Host "$pcName ($ip) : $result" -ForegroundColor Green
        }
    } catch {
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}