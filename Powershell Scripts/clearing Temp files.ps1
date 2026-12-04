$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Aggressively clearing Temp and %Temp% (student) across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ScriptBlock {
                $targetPaths = @(
                    "C:\Windows\Temp\*",
                    "C:\Users\student\AppData\Local\Temp\*"
                )
                
                $deleted = 0
                $locked = 0

                foreach ($path in $targetPaths) {
                    # Grab absolutely every file and subfolder in the temp paths
                    $items = Get-ChildItem -Path $path -Recurse -Force -ErrorAction SilentlyContinue
                    
                    # Sort by length descending so it deletes files inside folders before deleting the folders themselves
                    $items = $items | Sort-Object -Property @{Expression={$_.FullName.Length}; Descending=$true}

                    foreach ($item in $items) {
                        try {
                            Remove-Item -Path $item.FullName -Force -Recurse -ErrorAction Stop
                            $deleted++
                        } catch {
                            $locked++
                        }
                    }
                }
                return "WIPED: $deleted items | LOCKED BY OS: $locked items"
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