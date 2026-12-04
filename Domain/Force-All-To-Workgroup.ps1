$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        $res = Invoke-Command -ComputerName $pc -ScriptBlock {
            # 1. Keep WinRM open across ALL firewall profiles (Domain, Private, Public) so remote access never breaks
            Get-NetConnectionProfile | Set-NetConnectionProfile -NetworkCategory Private -ErrorAction SilentlyContinue
            if (Get-NetFirewallRule -Name "WinRM-HTTP" -ErrorAction SilentlyContinue) {
                Set-NetFirewallRule -Name "WinRM-HTTP" -Profile Any -Enabled True
            } else {
                New-NetFirewallRule -Name "WinRM-HTTP" -DisplayName "Windows Remote Management (HTTP-In)" -Enabled True -Direction Inbound -Protocol TCP -LocalPort 5985 -Profile Any -Action Allow | Out-Null
            }

            $cs = Get-WmiObject -Class Win32_ComputerSystem
            $oldDomain = $cs.Domain

            # 2. Skip only if already completely out of domain AND named WORKGROUP
            if ($cs.PartOfDomain -eq $false -and $cs.Domain -eq "WORKGROUP") {
                return "ALREADY IN WORKGROUP"
            }

            # 3. Force unjoin from ANY active or dead domain locally (Flag 0 = no server contact needed)
            if ($cs.PartOfDomain -eq $true) {
                $null = $cs.UnjoinDomainOrWorkgroup($null, $null, 0)
            }

            # 4. Set workgroup name cleanly to WORKGROUP (Flag 0)
            $wg = $cs.JoinDomainOrWorkgroup("WORKGROUP", $null, $null, $null, 0)

            if ($wg.ReturnValue -eq 0) {
                Restart-Computer -Force
                return "CHANGED ($oldDomain -> WORKGROUP) & REBOOTING"
            } else {
                return "WMI ERROR: $($wg.ReturnValue)"
            }
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : $res" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
