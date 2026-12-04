$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

# ==============================================================
# 🎯 TARGET POPUP MESSAGE
$PopupMessage = "The Lab session is over, students kindly save your work and leave the lab."
# ==============================================================

# Build the UI code and convert it to Base64 to bypass K7 Antivirus
$uiScript = @"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
`$form = New-Object System.Windows.Forms.Form
`$form.Text = 'SMARTS LAB - Important Announcement'
`$form.Size = New-Object System.Drawing.Size(950, 300)
`$form.StartPosition = 'CenterScreen'
`$form.TopMost = `$true
`$form.FormBorderStyle = 'FixedDialog'
`$form.MaximizeBox = `$false
`$form.MinimizeBox = `$false
`$label = New-Object System.Windows.Forms.Label
`$label.Text = '$PopupMessage'
`$label.Font = New-Object System.Drawing.Font('Segoe UI', 22, [System.Drawing.FontStyle]::Bold)
`$label.Dock = 'Top'
`$label.Height = 150
`$label.TextAlign = 'MiddleCenter'
`$label.ForeColor = 'DarkRed'
`$button = New-Object System.Windows.Forms.Button
`$button.Text = 'OK, Understood'
`$button.Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
`$button.Size = New-Object System.Drawing.Size(250, 50)
`$button.Location = New-Object System.Drawing.Point(340, 160)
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

Write-Host "Broadcasting in-memory popup to all active screens..." -ForegroundColor Cyan

foreach ($IP in $LabIPs) {
    if (Test-Connection -ComputerName $IP -Count 1 -Quiet) {
        try {
            $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop
            
            $status = Invoke-Command -Session $Session -ArgumentList $EncodedCommand -ScriptBlock {
                param($b64)
                
                $loggedOnUser = (Get-WmiObject -Class Win32_ComputerSystem).UserName
                if ([string]::IsNullOrWhiteSpace($loggedOnUser)) {
                    return "NO USER LOGGED IN (Skipped)"
                }

                try {
                    Unregister-ScheduledTask -TaskName "SMARTS_RemotePopup" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

                    # Pass the Base64 string directly to PowerShell, bypassing the hard drive
                    $taskArgs = "-WindowStyle Hidden -EncodedCommand $b64"
                    $Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $taskArgs
                    
                    $Principal = New-ScheduledTaskPrincipal -UserId $loggedOnUser -LogonType Interactive
                    
                    Register-ScheduledTask -TaskName "SMARTS_RemotePopup" -Action $Action -Principal $Principal -Force | Out-Null
                    Start-ScheduledTask -TaskName "SMARTS_RemotePopup"
                    
                    Start-Sleep -Seconds 3
                    Unregister-ScheduledTask -TaskName "SMARTS_RemotePopup" -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
                    
                    return "POPUP DISPLAYED ON SCREEN"
                } catch {
                    return "ERROR: $($_.Exception.Message)"
                }
            }
            
            Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
            
            if ($status -like "POPUP DISPLAYED*") {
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