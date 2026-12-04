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
            $ConfirmPreference = "None"
            $wallPath = "C:\Wall_vit\wallpaper.png"
            $lockPath = "C:\Wall_vit\lockscreen.png"

            if (-not (Test-Path $wallPath) -or -not (Test-Path $lockPath)) {
                return "MISSING IMAGE FILES IN C:\Wall_vit"
            }

            # 1. Grant Read permissions on C:\Wall_vit so student and SYSTEM LockScreen can read the files
            cmd.exe /c "icacls `"C:\Wall_vit`" /grant Users:(OI)(CI)RX Everyone:(OI)(CI)RX SYSTEM:(OI)(CI)F /T /C /Q >nul 2>&1"

            # 2. Set Machine-Wide Lock Screen & Desktop Wallpaper (Applies to Admin, student, and Sign-in Screen)
            $cspPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP"
            if (-not (Test-Path $cspPath)) { New-Item -Path $cspPath -Force | Out-Null }
            Set-ItemProperty -Path $cspPath -Name "LockScreenImagePath" -Value $lockPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "LockScreenImageUrl" -Value $lockPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "LockScreenImageStatus" -Value 1 -Type DWord -Force
            Set-ItemProperty -Path $cspPath -Name "DesktopImagePath" -Value $wallPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "DesktopImageUrl" -Value $wallPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "DesktopImageStatus" -Value 1 -Type DWord -Force

            $polPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization"
            if (-not (Test-Path $polPath)) { New-Item -Path $polPath -Force | Out-Null }
            Set-ItemProperty -Path $polPath -Name "LockScreenImage" -Value $lockPath -Type String -Force

            # 3. Helper function to set Wallpaper in a User Registry Hive
            function Set-UserWallpaperHive ($hiveRoot) {
                $deskKey = "$hiveRoot\Control Panel\Desktop"
                if (-not (Test-Path $deskKey)) { New-Item -Path $deskKey -Force | Out-Null }
                Set-ItemProperty -Path $deskKey -Name "WallPaper" -Value $wallPath -Type String -Force
                Set-ItemProperty -Path $deskKey -Name "WallpaperStyle" -Value "10" -Type String -Force
                Set-ItemProperty -Path $deskKey -Name "TileWallpaper" -Value "0" -Type String -Force

                $sysPolKey = "$hiveRoot\Software\Microsoft\Windows\CurrentVersion\Policies\System"
                if (-not (Test-Path $sysPolKey)) { New-Item -Path $sysPolKey -Force | Out-Null }
                Set-ItemProperty -Path $sysPolKey -Name "Wallpaper" -Value $wallPath -Type String -Force
                Set-ItemProperty -Path $sysPolKey -Name "WallpaperStyle" -Value "4" -Type String -Force
            }

            # 4. Apply to Admin (Current WinRM Session HKCU) and Default User
            Set-UserWallpaperHive "HKCU:"
            Set-UserWallpaperHive "Registry::HKEY_USERS\.DEFAULT"

            # 5. Apply to 'student' (Check if logged in under HKEY_USERS, otherwise load NTUSER.DAT)
            $studentUser = Get-LocalUser -Name "student" -ErrorAction SilentlyContinue
            if ($studentUser) {
                $studentSid = $studentUser.SID.Value
                $loadedHive = "Registry::HKEY_USERS\$studentSid"
                if (Test-Path $loadedHive) {
                    Set-UserWallpaperHive $loadedHive
                } elseif (Test-Path "C:\Users\student\NTUSER.DAT") {
                    cmd.exe /c "reg load HKU\TempStudent `"C:\Users\student\NTUSER.DAT`" >nul 2>&1"
                    Set-UserWallpaperHive "Registry::HKEY_USERS\TempStudent"
                    [GC]::Collect()
                    [GC]::WaitForPendingFinalizers()
                    cmd.exe /c "reg unload HKU\TempStudent >nul 2>&1"
                }
            }

            # 6. Clear old cached wallpapers & folders silently (-Recurse -Confirm:$false prevents popups)
            foreach ($u in @("Admin", "student")) {
                $themeDir = "C:\Users\$u\AppData\Roaming\Microsoft\Windows\Themes"
                if (Test-Path $themeDir) {
                    Remove-Item "$themeDir\Transcoded*" -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
                    Remove-Item "$themeDir\CachedFiles\*" -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
                }
            }

            # 7. Instantly refresh the live Desktop Wallpaper on the currently logged-in session
            $refreshCmd = "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class W { [DllImport(\`"user32.dll\`", CharSet=CharSet.Auto)] public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni); }'; [W]::SystemParametersInfo(20, 0, '$wallPath', 3)"
            $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -Command `"$refreshCmd`""
            $principal = New-ScheduledTaskPrincipal -GroupId "Users" -RunLevel Limited
            Register-ScheduledTask -TaskName "RefreshLabWallpaper" -Action $action -Principal $principal -Force | Out-Null
            Start-ScheduledTask -TaskName "RefreshLabWallpaper" -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
            Unregister-ScheduledTask -TaskName "RefreshLabWallpaper" -Confirm:$false -ErrorAction SilentlyContinue

            return "WALLPAPER & LOCKSCREEN APPLIED (Admin & student)"
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : $status" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}