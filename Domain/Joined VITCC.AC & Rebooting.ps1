$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 5..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        $result = Invoke-Command -ComputerName $pc -ScriptBlock {
            $cs = Get-WmiObject -Class Win32_ComputerSystem
            
            # Skip if already joined to VITCC.AC
            if ($cs.Domain -eq "VITCC.AC") {
                return "ALREADY ON VITCC.AC"
            }

            # Force local unjoin from dead domain & join VITCC.AC
            $unjoin = $cs.UnjoinDomainOrWorkgroup($null, $null, 0)
            $join   = $cs.JoinDomainOrWorkgroup("VITCC.AC", "4GSEUfeuVqfv##", "VITCC.AC\domacc", $null, 3)

            if ($join.ReturnValue -eq 0) {
                Restart-Computer -Force
                return "SUCCESS (Joined VITCC.AC & Rebooting)"
            } else {
                return "FAILED (Unjoin: $($unjoin.ReturnValue) | Join: $($join.ReturnValue))"
            }
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : $result" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
