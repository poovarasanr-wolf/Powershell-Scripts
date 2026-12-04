$pass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

Write-Host "Checking which PCs are online..." -ForegroundColor Cyan
$onlinePCs = $allPCs | Where-Object { Test-Connection -ComputerName $_ -Count 1 -Quiet }
$offlinePCs = $allPCs | Where-Object { $_ -notin $onlinePCs }

$results = @()

# Query all online PCs AT THE SAME TIME (Parallel)
foreach ($pc in $onlinePCs) {
    $cred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $pass)
    try {
        $user = Invoke-Command -ComputerName $pc -ScriptBlock { Get-LocalUser -Name "student" } -Credential $cred -Authentication Negotiate -ErrorAction Stop
        $status = if ($user.Enabled) { "ENABLED" } else { "DISABLED" }
        Write-Host "$pc : $status" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}

foreach ($pc in $offlinePCs) {
    Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
}
