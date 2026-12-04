$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force

Write-Host "`n=== Lab Mode Switcher + Force Logoff (AB3-311-01 to AB3-311-70) ===" -ForegroundColor Cyan
Write-Host "  [1] NORMAL MODE : Student ON  | Exam OFF (logs off Exam & Student)" -ForegroundColor Green
Write-Host "  [2] EXAM MODE   : Exam ON     | Student OFF (logs off Student & Exam)" -ForegroundColor Yellow

$choice = ""
while ($choice -notin @("1", "2")) {
    $choice = (Read-Host "Enter 1 for NORMAL MODE or 2 for EXAM MODE").Trim()
}

$mode = if ($choice -eq "1") { "NORMAL" } else { "EXAM" }
$modeDesc = if ($mode -eq "NORMAL") { "NORMAL MODE (Student ON, Exam OFF)" } else { "EXAM MODE (Exam ON, Student OFF)" }

$confirm = (Read-Host "Type YES to apply $modeDesc and log off active Student/Exam sessions across all 70 client PCs").Trim()
if ($confirm -ne "YES") {
    Write-Host "Cancelled. No changes were made." -ForegroundColor Yellow
    return
}

Write-Host "`nApplying $modeDesc across all 70 client PCs..." -ForegroundColor Cyan

1..70 | ForEach-Object {
    $pcNum = $_
    if ($pcNum -eq 1) { $ip = "172.16.9.71" } else { $ip = "172.16.9.$pcNum" }
    $pcName = "AB3-311-$("{0:D2}" -f $pcNum)"

    $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    if (-not $isOnline) {
        Start-Sleep -Seconds 5
        $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    }

    if (-not $isOnline) {
        Write-Host "$pcName ($ip) : OFFLINE" -ForegroundColor DarkGray
        return
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$ip\admin", $clientAdminPass)
    try {
        $result = Invoke-Command -ComputerName $ip -Credential $localCred -ArgumentList $mode -ScriptBlock {
            param($targetMode)

            $allUsers = @(Get-LocalUser -ErrorAction SilentlyContinue)
            $studentAcct = $allUsers | Where-Object { $_.Name -eq "Student" } | Select-Object -First 1
            $examAcct    = $allUsers | Where-Object { $_.Name -eq "Exam" }    | Select-Object -First 1

            $studentStatus = "NOT_FOUND"
            $examStatus    = "NOT_FOUND"
            $loggedOffSessions = New-Object System.Collections.Generic.List[string]

            # 1. Log off any active Student or Exam sessions
            $targetAccountNames = @("Student", "Exam")
            $queryOutput = quser 2>$null
            if ($queryOutput) {
                foreach ($line in $queryOutput) {
                    # Skip header line
                    if ($line -match '^\s*USERNAME\s+SESSIONNAME') { continue }

                    # Split on 2+ spaces to extract fields reliably
                    $tokens = ($line.Trim() -split '\s{2,}')
                    if ($tokens.Count -lt 2) { continue }

                    $sessionUser = $tokens[0].Trim()
                    # quser prefixes disconnected or console/RDP session names with '>' or '#'
                    $cleanUser = $sessionUser -replace '^[>#]', ''

                    # Session ID is typically the numeric token (e.g. "1", "2")
                    $sessionId = $null
                    for ($i = 1; $i -lt $tokens.Count; $i++) {
                        if ($tokens[$i].Trim() -match '^\d+$') {
                            $sessionId = $tokens[$i].Trim()
                            break
                        }
                    }

                    if ($sessionId -and ($targetAccountNames -contains $cleanUser)) {
                        logoff $sessionId 2>$null
                        Start-Sleep -Milliseconds 300
                        $loggedOffSessions.Add("$cleanUser(ID:$sessionId)")
                    }
                }
            }

            # 2. Switch account states
            if ($targetMode -eq "NORMAL") {
                if ($studentAcct) {
                    if ($studentAcct.Enabled) { $studentStatus = "ALREADY_ON" }
                    else { Enable-LocalUser -InputObject $studentAcct -ErrorAction Stop; $studentStatus = "ENABLED" }
                }
                if ($examAcct) {
                    if (-not $examAcct.Enabled) { $examStatus = "ALREADY_OFF" }
                    else { Disable-LocalUser -InputObject $examAcct -ErrorAction Stop; $examStatus = "DISABLED" }
                }
            } else {
                if ($examAcct) {
                    if ($examAcct.Enabled) { $examStatus = "ALREADY_ON" }
                    else { Enable-LocalUser -InputObject $examAcct -ErrorAction Stop; $examStatus = "ENABLED" }
                }
                if ($studentAcct) {
                    if (-not $studentAcct.Enabled) { $studentStatus = "ALREADY_OFF" }
                    else { Disable-LocalUser -InputObject $studentAcct -ErrorAction Stop; $studentStatus = "DISABLED" }
                }
            }

            [PSCustomObject]@{
                Student   = $studentStatus
                Exam      = $examStatus
                LoggedOff = if ($loggedOffSessions.Count -gt 0) { ($loggedOffSessions -join ", ") } else { "NONE" }
            }
        } -ErrorAction Stop

        Write-Host "$pcName ($ip) : Student=$($result.Student) | Exam=$($result.Exam) | LoggedOff=$($result.LoggedOff)" -ForegroundColor Green
    } catch {
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}