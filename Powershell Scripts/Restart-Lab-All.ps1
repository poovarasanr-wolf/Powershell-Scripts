$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

$confirm = Read-Host "Are you sure you want to RESTART all online lab PCs? (Type YES to continue)"
if ($confirm -ne "YES") {
    Write-Host "Restart cancelled." -ForegroundColor Yellow
    return
}

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        Invoke-Command -ComputerName $pc -ScriptBlock {
            Restart-Computer -Force
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : RESTARTING" -ForegroundColor Cyan
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
