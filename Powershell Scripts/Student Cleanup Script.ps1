$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Running DOUBLE SAFE Student Profile Cleanup across lab PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ScriptBlock {
                $deleted = 0
                $locked = 0

                # ====================================================================
                # 🛡️ DOUBLE SAFE PROTECTIONS 
                # ====================================================================
                $protectedFolders = @(
                    "appdata", "desktop", "documents", "downloads", "pictures", "music", "videos", 
                    "favorites", "oracle", "contacts", "links", "saved games", "searches", 
                    "onedrive", "3d objects", "virtualbox vms", "application data", "cookies", 
                    "local settings", "my documents", "nethood", "printhood", "recent", "sendto", 
                    "start menu", "templates"
                )
                
                $protectedFiles = @("ntuser.dat", "ntuser", "usrclass", "desktop.ini", "default.migrated")
                # ====================================================================

                # Target specifically the user data folders
                $studentDataPaths = @(
                    "C:\Users\student\Desktop\*", "C:\Users\student\Documents\*", 
                    "C:\Users\student\Downloads\*", "C:\Users\student\Pictures\*", 
                    "C:\Users\student\Music\*", "C:\Users\student\Videos\*"
                )

                # Target the Temp and Recycle Bin paths
                $trashPaths = @(
                    "C:\Users\student\AppData\Local\Temp\*", "C:\Windows\Temp\*", 'C:\$Recycle.Bin\*'
                )

                # 1. Process Student Data with the Double Safe Filters
                foreach ($path in $studentDataPaths) {
                    # Grab files and cross-reference against the protected arrays
                    $items = Get-ChildItem -Path $path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
                        $itemName = $_.Name.ToLower()
                        $isShortcut = ($_.Extension -eq '.lnk')
                        
                        # Check if the exact name matches your protected files or folders
                        $isFileProtected = ($protectedFiles -contains $itemName) -or ($itemName -match "ntuser")
                        $isFolderProtected = ($_.PSIsContainer -and ($protectedFolders -contains $itemName))
                        
                        # Only keep the item if it is NOT a shortcut, NOT a protected file, and NOT a protected folder
                        -not ($isShortcut -or $isFileProtected -or $isFolderProtected)
                    }
                    
                    $items = $items | Sort-Object -Property @{Expression={$_.FullName.Length}; Descending=$true}
                    
                    foreach ($item in $items) {
                        try { Remove-Item -Path $item.FullName -Force -Recurse -ErrorAction Stop; $deleted++ } catch { $locked++ }
                    }
                }

                # 2. Process Temp and Recycle Bin (No exclusions needed here except OS locks)
                foreach ($path in $trashPaths) {
                    $items = Get-ChildItem -Path $path -Recurse -Force -ErrorAction SilentlyContinue
                    $items = $items | Sort-Object -Property @{Expression={$_.FullName.Length}; Descending=$true}
                    
                    foreach ($item in $items) {
                        try { Remove-Item -Path $item.FullName -Force -Recurse -ErrorAction Stop; $deleted++ } catch { $locked++ }
                    }
                }

                return "CLEANED: $deleted items | LOCKED: $locked items (Double Safe Active)"
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            Write-Host "[$IP] : $status" -ForegroundColor Green
        } catch {
            Write-Host "[$IP] : WINRM ERROR ($($_.Exception.Message))" -ForegroundColor Red
        }
    } else {
        Write-Host "[$IP] : OFFLINE" -ForegroundColor DarkGray
    }
}