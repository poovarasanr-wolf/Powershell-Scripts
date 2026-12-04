$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$rebootNow = $false   # Change to $true if you want all 70 PCs to restart immediately

$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        Invoke-Command -ComputerName $pc -ScriptBlock {
            param($doReboot)
            $winlogon = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
            Set-ItemProperty -Path $winlogon -Name "AutoAdminLogon" -Value "0" -Type String
            Remove-ItemProperty -Path $winlogon -Name "DefaultPassword" -ErrorAction SilentlyContinue

            if ($doReboot) { Restart-Computer -Force }
        } -ArgumentList $rebootNow -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : AUTO-LOGIN DISABLED" -ForegroundColor Yellow
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
