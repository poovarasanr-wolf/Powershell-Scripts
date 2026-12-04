$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 SHUTDOWN SETTINGS
$ShutdownDelaySeconds = 300 # 300 = 5 minutes

# Using `n`n to create a double line break for better readability
$PopupMessage = "The Lab session is over, students kindly save your work and leave the lab.`n`nThe system will automatically shut down in 5 minutes."
# ==============================================================

# Build the Massive UI Popup in memory
$uiScript = @"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
`$form = New-Object System.Windows.Forms.Form
`$form.Text = 'SMARTS LAB - SYSTEM SHUTDOWN WARNING'
`$form.Size = New-Object System.Drawing.Size(1000, 350)
`$form.StartPosition = 'CenterScreen'
`$form.TopMost = `$true
`$form.FormBorderStyle = 'FixedDialog'
`$form.MaximizeBox = `$false
`$form.MinimizeBox = `$false
`$label = New-Object System.Windows.Forms.Label
`$label.Text = '$PopupMessage'
`$label.Font = New-Object System.Drawing.Font('Segoe UI', 20, [System.Drawing.FontStyle]::Bold)
`$label.Dock = 'Top'
`$label.Height = 200
`$label.TextAlign = 'MiddleCenter'
`$label.ForeColor = 'DarkRed'
`$button = New-Object System.Windows.Forms.Button
`$button.Text = 'I Understand - Save My Work'
`$button.Font = New-Object System.Drawing.Font('Segoe UI', 16, [System.Drawing.FontStyle]::Bold)
`$button.Size = New-Object System.Drawing.Size(350, 50)
`$button.Location = New-Object System.Drawing.Point(315, 220)
`$button.Add_Click({ `$form.Close() })
`$form.Controls.Add(`$label)
`$form.Controls.Add(`$button)
`$form.ShowDialog() | Out-Null
"@

$bytes = [System.Text.Encoding]::Unicode.GetBytes($uiScript)
$EncodedCommand = [Convert]::ToBase64String($bytes)

$LabIPs = @()
1..70 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}

Write-Host "Initiating Shutdown Timer & Interactive Popup..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ArgumentList $EncodedCommand, $ShutdownDelaySeconds -ScriptBlock {
                param($b64, $delay)
                
                # 1. Start the actual shutdown timer securely in the background
                shutdown.exe /s /t $delay /f /c "Automated Lab Shutdown"
                
                # 2. Push the massive un-ignorable popup to the user's physical screen
                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName
                if ([string]::IsNullOrWhiteSpace($loggedOnUser)) {
                    return "TIMER STARTED (No user logged in, skipped UI)"
                }

                try {
                    Unregister-ScheduledTask -TaskName "SMARTS_ShutdownMsg" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                    
                    $taskArgs = "-WindowStyle Hidden -EncodedCommand $b64"
                    $Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $taskArgs
                    $Principal = New-ScheduledTaskPrincipal -UserId $loggedOnUser -LogonType Interactive
                    
                    Register-ScheduledTask -TaskName "SMARTS_ShutdownMsg" -Action $Action -Principal $Principal -Force | Out-Null
                    Start-ScheduledTask -TaskName "SMARTS_ShutdownMsg"
                    
                    Start-Sleep -Seconds 3
                    Unregister-ScheduledTask -TaskName "SMARTS_ShutdownMsg" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                    
                    return "TIMER STARTED & POPUP DISPLAYED"
                } catch {
                    return "TIMER STARTED (Popup failed: $($_.Exception.Message))"
                }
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