2..71 | ForEach-Object {
    $pc = "AB3-311-{0:D2}" -f $_
    
    # Skip your own admin PC (AB3-311-66)
    if ($pc -eq $env:COMPUTERNAME) { return }
    
    # Skip offline / powered-off PCs quickly
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "[OFFLINE] $pc is unreachable" -ForegroundColor DarkGray
        return
    }

    Write-Host "[ONLINE] Configuring WinRM & Firewall on $pc ..." -ForegroundColor Cyan
    psexec.exe \\$pc -u "$pc\Admin" -p "smarts" -s -accepteula powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Enable-PSRemoting -SkipNetworkProfileCheck -Force; New-NetFirewallRule -Name 'WinRM-HTTP' -DisplayName 'Windows Remote Management (HTTP-In)' -Enabled True -Direction Inbound -Protocol TCP -LocalPort 5985 -Action Allow"
}
