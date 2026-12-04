$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 UNIVERSAL TARGET: Select one application to open
# Uncomment the one you want to use (remove the # at the start)

# Example 1: Web Browser
$Executable = "chrome.exe"
$Arguments = "https://vit.ac.in"

# Example 2: Simple Windows App
# $Executable = "notepad.exe"
# $Arguments = ""

# Example 3: Command Prompt with an active command
# $Executable = "cmd.exe"
# $Arguments = "/k echo Welcome to SMARTS LAB!"

# Example 4: Custom Software Path
# $Executable = "C:\Program Files\SMARTS LAB Portal\SMARTS LAB Portal.exe"
# $Arguments = ""
# ==============================================================

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Launching interactively on all online physical monitors..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ArgumentList $Executable, $Arguments -ScriptBlock {
                param($appExe, $appArgs)
                
                # 1. Detect who is physically looking at the monitor right now
                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName
                if ([string]::IsNullOrWhiteSpace($loggedOnUser)) {
                    return "NO USER LOGGED IN"
                }

                try {
                    # Clean up any stuck tasks from previous runs
                    Unregister-ScheduledTask -TaskName "SMARTS_RemoteLaunch" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

                    # The double quotes inside the string protect paths with spaces (like Program Files)
                    $taskArgs = "/c start `"`" `"$appExe`" $appArgs"
                    $Action = New-ScheduledTaskAction -Execute "cmd.exe" -Argument $taskArgs
                    
                    # LogonType Interactive forces the GUI onto the physical screen
                    $Principal = New-ScheduledTaskPrincipal -UserId $loggedOnUser -LogonType Interactive
                    
                    Register-ScheduledTask -TaskName "SMARTS_RemoteLaunch" -Action $Action -Principal $Principal -Force | Out-Null
                    Start-ScheduledTask -TaskName "SMARTS_RemoteLaunch"
                    
                    # Wait 3 seconds for it to spawn, then clean up the task
                    Start-Sleep -Seconds 3
                    Unregister-ScheduledTask -TaskName "SMARTS_RemoteLaunch" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                    
                    return "LAUNCHED WITH INTERACTIVE TOKEN ($loggedOnUser)"
                } catch {
                    return "ERROR: $($_.Exception.Message)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -like "LAUNCHED*") {
                Write-Host "[$IP] : $status" -ForegroundColor Green
            } elseif ($status -like "NO USER*") {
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