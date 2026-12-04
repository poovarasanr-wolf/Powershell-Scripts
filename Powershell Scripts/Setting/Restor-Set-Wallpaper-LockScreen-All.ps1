$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
# Set to 5..7 to fix AB3-311-01 to 12 immediately, or 1..70 for all PCs
$allPCs = 13..13 | ForEach-Object { "AB3-311-{0:D2}" -f $_ } | Where-Object { $_ -ne $env:COMPUTERNAME }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        $status = Invoke-Command -ComputerName $pc -ScriptBlock {
            $ConfirmPreference = "None"
            $ErrorActionPreference = "Continue"
            $wallPath = "C:\Wall_vit\wallpaper.png"
            $lockPath = "C:\Wall_vit\lockscreen.png"

            # 1. Take ownership of C:\Wall_vit and remove the broken /deny rules
            cmd.exe /c "takeown /F `"C:\Wall_vit`" /A /R /D Y >nul 2>&1"
            cmd.exe /c "attrib -R -S -H `"C:\Wall_vit\*`" /S /D >nul 2>&1"
            cmd.exe /c "icacls `"C:\Wall_vit`" /remove:d student /T /C /Q >nul 2>&1"
            cmd.exe /c "icacls `"C:\Wall_vit`" /reset /T /C /Q >nul 2>&1"
            cmd.exe /c "icacls `"C:\Wall_vit`" /grant Administrators:(OI)(CI)F SYSTEM:(OI)(CI)F Users:(OI)(CI)RX Everyone:(OI)(CI)RX /T /C /Q >nul 2>&1"

            if (-not (Test-Path $wallPath) -or -not (Test-Path $lockPath)) {
                return "MISSING IMAGE FILES IN C:\Wall_vit"
            }

            # 2. Repair permissions on the Themes folder for both Admin and student
            foreach ($u in @("Admin", "student")) {
                $themeDir = "C:\Users\$u\AppData\Roaming\Microsoft\Windows\Themes"
                if (Test-Path $themeDir) {
                    cmd.exe /c "takeown /F `"$themeDir`" /A /R /D Y >nul 2>&1"
                    cmd.exe /c "attrib -R -S -H `"$themeDir\*`" /S /D >nul 2>&1"
                    cmd.exe /c "icacls `"$themeDir`" /remove:d student /T /C /Q >nul 2>&1"
                    cmd.exe /c "icacls `"$themeDir`" /reset /T /C /Q >nul 2>&1"
                }
            }

            # 3. Remove conflicting ActiveDesktop policy keys that cause a black screen
            Remove-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "Wallpaper", "WallpaperStyle" -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\ActiveDesktop" -Name "NoChangingWallPaper" -Force -ErrorAction SilentlyContinue

            # 4. Set Machine-Wide PersonalizationCSP (Uses wallpaper.png directly)
            $cspPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP"
            if (-not (Test-Path $cspPath)) { New-Item -Path $cspPath -Force | Out-Null }
            Set-ItemProperty -Path $cspPath -Name "LockScreenImagePath" -Value $lockPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "LockScreenImageUrl" -Value $lockPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "LockScreenImageStatus" -Value 1 -Type DWord -Force
            Set-ItemProperty -Path $cspPath -Name "DesktopImagePath" -Value $wallPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "DesktopImageUrl" -Value $wallPath -Type String -Force
            Set-ItemProperty -Path $cspPath -Name "DesktopImageStatus" -Value 1 -Type DWord -Force

            # 5. Helper function to restore clean wallpaper settings in User Hives
            function Restore-UserWallpaperHive ($hiveRoot) {
                Remove-ItemProperty -Path "$hiveRoot\Software\Microsoft\Windows\CurrentVersion\Policies\System" -Name "Wallpaper", "WallpaperStyle" -Force -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path "$hiveRoot\Software\Microsoft\Windows\CurrentVersion\Policies\ActiveDesktop" -Name "NoChangingWallPaper" -Force -ErrorAction SilentlyContinue

                $deskKey = "$hiveRoot\Control Panel\Desktop"
                if (-not (Test-Path $deskKey)) { New-Item -Path $deskKey -Force | Out-Null }
                Set-ItemProperty -Path $deskKey -Name "WallPaper" -Value $wallPath -Type String -Force
                Set-ItemProperty -Path $deskKey -Name "WallpaperStyle" -Value "10" -Type String -Force
                Set-ItemProperty -Path $deskKey -Name "TileWallpaper" -Value "0" -Type String -Force
            }

            Restore-UserWallpaperHive "HKCU:"
            Restore-UserWallpaperHive "Registry::HKEY_USERS\.DEFAULT"

            $studentUser = Get-LocalUser -Name "student" -ErrorAction SilentlyContinue
            if ($studentUser) {
                $studentSid = $studentUser.SID.Value
                $loadedHive = "Registry::HKEY_USERS\$studentSid"
                if (Test-Path $loadedHive) {
                    Restore-UserWallpaperHive $loadedHive
                } elseif (Test-Path "C:\Users\student\NTUSER.DAT") {
                    cmd.exe /c "reg load HKU\TempStudent `"C:\Users\student\NTUSER.DAT`" >nul 2>&1"
                    Restore-UserWallpaperHive "Registry::HKEY_USERS\TempStudent"
                    [GC]::Collect()
                    [GC]::WaitForPendingFinalizers()
                    cmd.exe /c "reg unload HKU\TempStudent >nul 2>&1"
                }
            }

            # 6. Rebuild TranscodedWallpaper cache and refresh the live student desktop
            foreach ($u in @("Admin", "student")) {
                $themeDir = "C:\Users\$u\AppData\Roaming\Microsoft\Windows\Themes"
                if (Test-Path $themeDir) {
                    Remove-Item "$themeDir\Transcoded*" -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
                    Remove-Item "$themeDir\CachedFiles\*" -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
                    Copy-Item -Path $wallPath -Destination "$themeDir\TranscodedWallpaper" -Force -ErrorAction SilentlyContinue
                }
            }

            $refreshCmd = "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class W { [DllImport(\`"user32.dll\`", CharSet=CharSet.Auto)] public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni); }'; [W]::SystemParametersInfo(20, 0, '$wallPath', 3); Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue"
            $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -Command `"$refreshCmd`""
            $principal = New-ScheduledTaskPrincipal -GroupId "Users" -RunLevel Limited
            Register-ScheduledTask -TaskName "RestoreLabWallpaper" -Action $action -Principal $principal -Force | Out-Null
            Start-ScheduledTask -TaskName "RestoreLabWallpaper" -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            Unregister-ScheduledTask -TaskName "RestoreLabWallpaper" -Confirm:$false -ErrorAction SilentlyContinue

            return "WALLPAPER RESTORED & PERMISSIONS FIXED"
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : $status" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}