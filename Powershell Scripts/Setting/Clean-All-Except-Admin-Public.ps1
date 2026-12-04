$localPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$allPCs = 67..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ }

foreach ($pc in $allPCs) {
    if (-not (Test-Connection -ComputerName $pc -Count 1 -Quiet)) {
        Write-Host "$pc : OFFLINE" -ForegroundColor DarkGray
        continue
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$pc\Admin", $localPass)

    try {
        $status = Invoke-Command -ComputerName $pc -ScriptBlock {
            $msg = @()
            
            # Strictly protect ONLY Admin, Public, and Windows hidden system profile folders
            # (PowerShell -notin is case-insensitive, so both 'Admin' and 'admin' are safe)
            $protected = @("Admin", "Public", "Default", "Default User", "All Users")

            # 1. Remove all non-protected WMI user profiles & registry keys
            $profiles = Get-CimInstance Win32_UserProfile | Where-Object {
                -not $_.Special -and $_.LocalPath -like "C:\Users\*"
            }

            foreach ($p in $profiles) {
                $folderName = Split-Path $p.LocalPath -Leaf
                if ($folderName -notin $protected) {
                    Remove-CimInstance -InputObject $p -ErrorAction SilentlyContinue
                    $msg += "Profile ($folderName)"
                }
            }

            # 2. Clean any leftover non-protected SID keys in ProfileList registry (prevents TEMP profile error)
            $regBase = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList"
            Get-ChildItem $regBase | ForEach-Object {
                $path = (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).ProfileImagePath
                if ($path -like "C:\Users\*") {
                    $folderName = Split-Path $path -Leaf
                    if ($folderName -notin $protected) {
                        Remove-Item $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            }

            # 3. Force-delete any remaining folders in C:\Users other than Admin & Public
            $folders = Get-ChildItem "C:\Users" -Force -Directory -ErrorAction SilentlyContinue
            foreach ($f in $folders) {
                if ($f.Name -notin $protected) {
                    $fullPath = $f.FullName
                    takeown /F "$fullPath" /R /D Y | Out-Null
                    icacls "$fullPath" /grant Administrators:F /T /C /Q | Out-Null
                    cmd.exe /c "rd /s /q `"$fullPath`""
                    if ($msg -notcontains "Profile ($($f.Name))") {
                        $msg += "Folder ($($f.Name))"
                    }
                }
            }

            if ($msg.Count -eq 0) { return "ALREADY CLEAN (Only Admin, Public)" }
            return "DELETED: " + ($msg -join ", ")
        } -Credential $localCred -Authentication Negotiate -ErrorAction Stop

        Write-Host "$pc : $status" -ForegroundColor Green
    }
    catch {
        Write-Host "$pc : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
