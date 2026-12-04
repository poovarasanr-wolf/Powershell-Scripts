$pass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $cred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $pass)
    try {
        Invoke-Command -ComputerName $pc -ScriptBlock { Disable-LocalUser -Name "student" } -Credential $cred -Authentication Negotiate -ErrorAction Stop
        Write-Host "$pc : DISABLED" -ForegroundColor Yellow
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
