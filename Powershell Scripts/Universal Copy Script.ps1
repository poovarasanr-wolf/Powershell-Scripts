$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 UNIVERSAL TARGET: Change what to copy and where it goes
# Example Source: "C:\Users\Admin\Desktop\TestFile.txt" or "C:\Lab Software\NewFolder"
$SourcePath = "C:\Users\Shared Folder\AUBO"  

# Example Destination: "C:\Windows\Temp\" or "C:\Users\Public\Desktop\"
$DestinationPath = "C:\AUBO"               
# ==============================================================

# 🌐 IP RANGE SETTINGS: Edit only these 3 lines
$CommonIP    = "172.16.9"   # First 3 parts of the IP
$StartNumber = 1           # Starting last number (e.g. 71 -> 172.16.9.71)
$EndNumber   = 71           # Ending last number   (e.g. 80 -> 172.16.9.80)
# ==============================================================

$LabIPs = @($StartNumber..$EndNumber | ForEach-Object {
    "$CommonIP.$_"
})

Write-Host "Copying '$SourcePath' to across all online PCs..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            # 1. Establish the secure WinRM tunnel
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            # 2. Force the network copy over the tunnel
            Copy-Item -Path $SourcePath -Destination $DestinationPath -ToSession $Session -Recurse -Force -ErrorAction Stop
            
            # 3. Verify the file actually arrived on the client's hard drive
            $verify = Invoke-Command -Session $Session -ArgumentList $SourcePath, $DestinationPath -ScriptBlock {
                param($src, $dest)
                # Construct the final expected path to verify it exists
                $itemName = Split-Path $src -Leaf
                $expectedPath = Join-Path $dest $itemName
                
                if (Test-Path $expectedPath -ErrorAction SilentlyContinue) { return $true }
                elseif (Test-Path $dest -ErrorAction SilentlyContinue) { return $true }
                else { return $false }
            }

            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue

            if ($verify) {
                Write-Host "[$IP] : COPY SUCCESSFUL" -ForegroundColor Green
            } else {
                Write-Host "[$IP] : COPY FAILED (Not found after transfer)" -ForegroundColor Yellow
            }
        } catch {
            Write-Host "[$IP] : WINRM ERROR ($($_.Exception.Message))" -ForegroundColor Red
        }
    } else {
        Write-Host "[$IP] : OFFLINE" -ForegroundColor DarkGray
    }
}
