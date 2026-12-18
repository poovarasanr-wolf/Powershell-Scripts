$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# 🌐 IP RANGE SETTINGS: Edit only these 3 lines
$CommonIP    = "172.16.9"   # First 3 parts of the IP
$StartNumber = 71           # Starting last number (e.g. 71 -> 172.16.9.71)
$EndNumber   = 71           # Ending last number   (e.g. 80 -> 172.16.9.80)
# ==============================================================

$LabIPs = @($StartNumber..$EndNumber | ForEach-Object {
    "$CommonIP.$_"
})

$Report = @()
Write-Host "Checking WinRM service status across $($LabIPs.Count) lab PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
        Write-Host "[$IP] : OFFLINE" -ForegroundColor DarkGray
        $Report += [PSCustomObject]@{ IP = $IP; Ping = "Offline"; WinRMService = "N/A"; StartupType = "N/A"; Details = "PC powered off or unreachable" }
        continue
    }

    $Tcp = New-Object System.Net.Sockets.TcpClient
    $PortOpen = $Tcp.BeginConnect($IP, 5985, $null, $null).AsyncWaitHandle.WaitOne(500, $false)
    $Tcp.Close()

    if (-not $PortOpen) {
        Write-Host "[$IP] : WINRM NOT RUNNING (Port 5985 Closed/Blocked)" -ForegroundColor Red
        $Report += [PSCustomObject]@{ IP = $IP; Ping = "Online"; WinRMService = "Not Running"; StartupType = "Unknown"; Details = "TCP 5985 closed or firewall blocked" }
        continue
    }

    try {
        $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
        $Svc = Invoke-Command -Session $Session -ScriptBlock {
            $s = Get-Service -Name "WinRM"
            [PSCustomObject]@{
                Status    = $s.Status.ToString()
                StartType = $s.StartType.ToString()
            }
        }
        Remove-PSSession -Session $Session -ErrorAction SilentlyContinue

        Write-Host "[$IP] : WINRM RUNNING (Startup: $($Svc.StartType))" -ForegroundColor Green
        $Report += [PSCustomObject]@{ IP = $IP; Ping = "Online"; WinRMService = $Svc.Status; StartupType = $Svc.StartType; Details = "Ready" }
    } catch {
        Write-Host "[$IP] : PORT 5985 OPEN - AUTH/CONFIG ERROR" -ForegroundColor Yellow
        $Report += [PSCustomObject]@{ IP = $IP; Ping = "Online"; WinRMService = "Port Open"; StartupType = "Unknown"; Details = $_.Exception.Message.Split("`n")[0] }
    }
}

Write-Host "`n================ WINRM STATUS SUMMARY ================" -ForegroundColor Cyan
Write-Host "Total PCs Checked : $($Report.Count)"
Write-Host "WinRM Running     : $(($Report | Where-Object { $_.WinRMService -eq 'Running' }).Count)" -ForegroundColor Green
Write-Host "WinRM Not Running : $(($Report | Where-Object { $_.WinRMService -eq 'Not Running' }).Count)" -ForegroundColor Red
Write-Host "Auth/Config Error : $(($Report | Where-Object { $_.WinRMService -eq 'Port Open' }).Count)" -ForegroundColor Yellow
Write-Host "Offline PCs       : $(($Report | Where-Object { $_.Ping -eq 'Offline' }).Count)" -ForegroundColor DarkGray

$Report | Format-Table -AutoSize
