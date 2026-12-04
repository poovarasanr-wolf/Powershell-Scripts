$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

# Safety confirmation prompt before shutting down the entire lab
$confirm = Read-Host "Are you sure you want to SHUT DOWN all online lab PCs? (Type YES to continue)"
if ($confirm -ne "YES") {
    Write-Host "Shutdown cancelled." -ForegroundColor Yellow
    return
}

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : ALREADY OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        Invoke-Command -ComputerName $pc -ScriptBlock {
            Stop-Computer -Force
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : SHUTTING DOWN" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
