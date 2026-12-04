$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        $status = Invoke-Command -ComputerName $pc -ScriptBlock {
            $ErrorActionPreference = "Continue"

            # 1. Clear Machine-wide and Admin-level locks so Admin is never blocked
            Remove-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoControlPanel" -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoControlPanel" -ErrorAction SilentlyContinue

            # 2. Function to safely apply policies ONLY to the target hive
            function Lock-StudentRegistry ($hiveRoot) {
                $expPol = "$hiveRoot\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer"
                if (-not (Test-Path $expPol)) { New-Item -Path $expPol -Force | Out-Null }

                # NoControlPanel = 1 safely blocks both modern Settings and legacy Control Panel
                Set-ItemProperty -Path $expPol -Name "NoControlPanel" -Value 1 -Type DWord -Force
                Set-ItemProperty -Path $expPol -Name "NoNetworkConnections" -Value 1 -Type DWord -Force
            }

            # 3. Apply policy to the 'student' user registry hive
            $studentUser = Get-LocalUser -Name "student" -ErrorAction SilentlyContinue
            if (-not $studentUser) { return "STUDENT NOT FOUND" }

            $studentSid = $studentUser.SID.Value
            $loadedHive = "Registry::HKEY_USERS\$studentSid"

            if (Test-Path $loadedHive) {
                Lock-StudentRegistry $loadedHive
            } elseif (Test-Path "C:\Users\student\NTUSER.DAT") {
                cmd.exe /c "reg load HKU\TempStudent `"C:\Users\student\NTUSER.DAT`" >nul 2>&1"
                Lock-StudentRegistry "Registry::HKEY_USERS\TempStudent"
                [GC]::Collect()
                [GC]::WaitForPendingFinalizers()
                cmd.exe /c "reg unload HKU\TempStudent >nul 2>&1"
            }

            # 4. Safely remove any previous NTFS file denies to prevent system instability
            $bins = @(
                "C:\Windows\ImmersiveControlPanel\SystemSettings.exe",
                "C:\Windows\System32\control.exe",
                "C:\Windows\System32\ncpa.cpl"
            )
            foreach ($bin in $bins) {
                if (Test-Path $bin) {
                    cmd.exe /c "icacls `"$bin`" /remove:d student /T /C /Q >nul 2>&1"
                }
            }

            # 5. Refresh Explorer for the active session to apply registry changes immediately
            $refreshCmd = "Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue"
            $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -Command `"$refreshCmd`""
            $principal = New-ScheduledTaskPrincipal -GroupId "Users" -RunLevel Limited
            Register-ScheduledTask -TaskName "RefreshSettingsLock" -Action $action -Principal $principal -Force | Out-Null
            Start-ScheduledTask -TaskName "RefreshSettingsLock" -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
            Unregister-ScheduledTask -TaskName "RefreshSettingsLock" -Confirm:$false -ErrorAction SilentlyContinue

            return "SETTINGS LOCKED SAFELY (Registry Policy Only)"
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : $status" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}