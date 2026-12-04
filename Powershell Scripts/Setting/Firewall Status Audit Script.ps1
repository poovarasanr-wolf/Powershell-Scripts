$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force

Write-Host "Auditing Windows Firewall Profiles across all 70 IPs..." -ForegroundColor Cyan

1..70 | ForEach-Object {
    $pcNum = $_
    
    # IP mapping including the fix for AB3-311-01
    if ($pcNum -eq 1) { $ip = "172.16.9.71" } else { $ip = "172.16.9.$pcNum" }
    $pcName = "AB3-311-$("{0:D2}" -f $pcNum)"
    
    # Ping Attempt with 5-Second Double-Check
    $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    if (-not $isOnline) {
        Start-Sleep -Seconds 5
        $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    }

    if (-not $isOnline) {
        Write-Host "$pcName ($ip) : OFFLINE" -ForegroundColor DarkGray
        return
    }

    # Ensure this matches the local admin account name you use for WinRM
    $localCred = New-Object System.Management.Automation.PSCredential ("$ip\admin", $clientAdminPass)
    
    try {
        $status = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            $profiles = Get-NetFirewallProfile
            
            # Extract the Enabled property (True/False) for each specific profile type
            $domain  = ($profiles | Where-Object Name -eq 'Domain').Enabled
            $private = ($profiles | Where-Object Name -eq 'Private').Enabled
            $public  = ($profiles | Where-Object Name -eq 'Public').Enabled
            
            return "Domain: $domain | Private: $private | Public: $public"
        } -ErrorAction Stop

        # Convert 'True/False' to 'ON/OFF' for easier reading
        $formattedStatus = $status -replace "True", "ON" -replace "False", "OFF"
        
        # Highlight PCs where the Public firewall is ON, as this blocks WinRM
        if ($formattedStatus -match "Public: ON") {
            Write-Host "$pcName ($ip) : $formattedStatus (WARNING: WinRM Risk)" -ForegroundColor Yellow
        } else {
            Write-Host "$pcName ($ip) : $formattedStatus" -ForegroundColor Green
        }
    } catch { 
        Write-Host "$pcName ($ip) : WINRM ERROR ($($_.Exception.Message))" -ForegroundColor Red 
    }
}