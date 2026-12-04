$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..71 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}
$LabIPs = $LabIPs | Select-Object -Unique

$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "Checking WinRM service status in parallel across $($LabIPs.Count) lab PCs..." -ForegroundColor Cyan

$WorkerScript = {
    param($IP, $Cred)

    if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
        return [PSCustomObject]@{
            IP           = $IP
            Ping         = "Offline"
            WinRMService = "N/A"
            StartupType  = "N/A"
            Details      = "PC powered off or unreachable"
        }
    }

    $Tcp = New-Object System.Net.Sockets.TcpClient
    $PortOpen = $Tcp.BeginConnect($IP, 5985, $null, $null).AsyncWaitHandle.WaitOne(500, $false)
    $Tcp.Close()

    if (-not $PortOpen) {
        return [PSCustomObject]@{
            IP           = $IP
            Ping         = "Online"
            WinRMService = "Not Running"
            StartupType  = "Unknown"
            Details      = "TCP 5985 closed or firewall blocked"
        }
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

        return [PSCustomObject]@{
            IP           = $IP
            Ping         = "Online"
            WinRMService = $Svc.Status
            StartupType  = $Svc.StartType
            Details      = "Ready"
        }
    } catch {
        return [PSCustomObject]@{
            IP           = $IP
            Ping         = "Online"
            WinRMService = "Port Open"
            StartupType  = "Unknown"
            Details      = $_.Exception.Message.Split("`n")[0]
        }
    }
}

# Execute up to 35 checks concurrently
$RunspacePool = [runspacefactory]::CreateRunspacePool(1, 35)
$RunspacePool.Open()

$Jobs = foreach ($IP in $LabIPs) {
    $PS = [powershell]::Create().AddScript($WorkerScript).AddArgument($IP).AddArgument($Cred)
    $PS.RunspacePool = $RunspacePool
    [PSCustomObject]@{
        Pipe   = $PS
        Handle = $PS.BeginInvoke()
    }
}

$Report = foreach ($Job in $Jobs) {
    $Job.Pipe.EndInvoke($Job.Handle)
    $Job.Pipe.Dispose()
}

$RunspacePool.Close()
$RunspacePool.Dispose()
$Stopwatch.Stop()

Write-Host "`n================ WINRM STATUS SUMMARY ================" -ForegroundColor Cyan
Write-Host "Time Elapsed      : $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2)) seconds" -ForegroundColor Cyan
Write-Host "Total PCs Checked : $($Report.Count)"
Write-Host "WinRM Running     : $(($Report | Where-Object { $_.WinRMService -eq 'Running' }).Count)" -ForegroundColor Green
Write-Host "WinRM Not Running : $(($Report | Where-Object { $_.WinRMService -eq 'Not Running' }).Count)" -ForegroundColor Red
Write-Host "Auth/Config Error : $(($Report | Where-Object { $_.WinRMService -eq 'Port Open' }).Count)" -ForegroundColor Yellow
Write-Host "Offline PCs       : $(($Report | Where-Object { $_.Ping -eq 'Offline' }).Count)" -ForegroundColor DarkGray

$Report | Format-Table -AutoSize