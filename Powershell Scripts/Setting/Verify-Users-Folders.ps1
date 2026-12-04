$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..2 | ForEach-Object { "AB3-311-{0:D2}" -f $_ }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) { continue }
    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)
    try {
        $users = Invoke-Command -ComputerName $pc -ScriptBlock {
            (Get-ChildItem "C:\Users" -Directory).Name -join ", "
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop
        Write-Host "$pc : $users" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
