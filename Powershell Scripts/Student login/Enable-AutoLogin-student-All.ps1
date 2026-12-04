$localPass   = ConvertTo-SecureString "smarts" -AsPlainText -Force
$studentPass = "student123"
$rebootNow   = $false   # Change to $true if you want all 70 PCs to restart immediately

$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        Invoke-Command -ComputerName $pc -ScriptBlock {
            param($sPass, $doReboot)
            $secPass = ConvertTo-SecureString $sPass -AsPlainText -Force

            # Ensure local 'student' account exists, is enabled, and uses 'student123'
            $user = Get-LocalUser -Name "student" -ErrorAction SilentlyContinue
            if (-not $user) {
                New-LocalUser -Name "student" -Password $secPass -AccountNeverExpires -PasswordNeverExpires | Out-Null
                Add-LocalGroupMember -Group "Users" -Member "student"
            } else {
                Set-LocalUser -Name "student" -Password $secPass
                Enable-LocalUser -Name "student"
            }

            # Configure Winlogon Registry for Automatic Login
            $winlogon = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
            Set-ItemProperty -Path $winlogon -Name "AutoAdminLogon" -Value "1" -Type String
            Set-ItemProperty -Path $winlogon -Name "DefaultUserName" -Value "student" -Type String
            Set-ItemProperty -Path $winlogon -Name "DefaultPassword" -Value $sPass -Type String
            Set-ItemProperty -Path $winlogon -Name "DefaultDomainName" -Value $env:COMPUTERNAME -Type String
            Remove-ItemProperty -Path $winlogon -Name "AutoLogonCount" -ErrorAction SilentlyContinue

            if ($doReboot) { Restart-Computer -Force }
        } -ArgumentList $studentPass, $rebootNow -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : AUTO-LOGIN ENABLED (student123)" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
