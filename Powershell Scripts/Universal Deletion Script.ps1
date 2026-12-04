$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 UNIVERSAL TARGET: Change this path to whatever you want to delete
$TargetPath = "C:\Hiden Icon Menu"
# ==============================================================

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Checking and deleting '$TargetPath' across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $status = Invoke-Command -ComputerName $IP -Credential $Cred -ArgumentList $TargetPath -ScriptBlock {
                param($path)
                
                if (Test-Path $path) {
                    try {
                        # Forcefully delete the file or folder and all its contents
                        Remove-Item -Path $path -Recurse -Force -ErrorAction Stop
                        return "DELETED SUCCESSFULLY"
                    } catch {
                        return "LOCKED/ACCESS DENIED"
                    }
                } else {
                    return "NOT FOUND (Already gone)"
                }
            } -ErrorAction Stop
            
            if ($status -eq "DELETED SUCCESSFULLY") {
                Write-Host "[$IP] : $status" -ForegroundColor Green
            } elseif ($status -eq "NOT FOUND (Already gone)") {
                Write-Host "[$IP] : $status" -ForegroundColor DarkGray
            } else {
                Write-Host "[$IP] : $status" -ForegroundColor Yellow
            }
        } catch {
            Write-Host "[$IP] : WINRM ERROR ($($_.Exception.Message))" -ForegroundColor Red
        }
    } else {
        Write-Host "[$IP] : OFFLINE" -ForegroundColor DarkGray
    }
}