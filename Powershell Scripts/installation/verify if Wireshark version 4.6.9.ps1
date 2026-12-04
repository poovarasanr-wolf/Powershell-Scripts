$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$targetVersion = "4.6.9"

Write-Host "Checking Wireshark installation across all 70 IPs..." -ForegroundColor Cyan

1..70 | ForEach-Object {
    $pcNum = $_
    
    # IP mapping including the fix for AB3-311-01
    if ($pcNum -eq 1) { $ip = "172.16.9.71" } else { $ip = "172.16.9.$pcNum" }
    $pcName = "AB3-311-$("{0:D2}" -f $pcNum)"
    
    # 1. Ping Attempt with 5-Second Double-Check
    $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    if (-not $isOnline) {
        Start-Sleep -Seconds 5
        $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    }

    if (-not $isOnline) {
        Write-Host "$pcName ($ip) : OFFLINE" -ForegroundColor DarkGray
        return
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$ip\admin", $clientAdminPass)
    
    try {
        $status = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            # Scan the registry for the Wireshark uninstaller key
            $uninstallKeys = @(
                "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
            )
            $app = Get-ItemProperty $uninstallKeys -ErrorAction SilentlyContinue | 
                   Where-Object { $_.DisplayName -match "Wireshark" } | 
                   Select-Object -First 1

            if ($app -and $app.DisplayVersion) {
                return $app.DisplayVersion
            }
            
            # Fallback: Check the file version directly if the registry key is missing
            $exePath = "C:\Program Files\Wireshark\Wireshark.exe"
            if (Test-Path $exePath) {
                return (Get-Item $exePath).VersionInfo.ProductVersion
            }

            return "NOT INSTALLED"
        } -ErrorAction Stop

        # Check the returned version against the target 4.6.9
        if ($status -match $targetVersion) { 
            Write-Host "$pcName ($ip) : INSTALLED (v$status)" -ForegroundColor Green 
        } elseif ($status -eq "NOT INSTALLED") {
            Write-Host "$pcName ($ip) : $status" -ForegroundColor Red
        } else { 
            Write-Host "$pcName ($ip) : VERSION MISMATCH (Found v$status)" -ForegroundColor Yellow 
        }
    } catch { 
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor DarkYellow 
    }
}