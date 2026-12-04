$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
Write-Host "Checking Admin, Student, and Exam accounts across all 70 client PCs..." -ForegroundColor Cyan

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
        Write-Host "`n$pcName ($ip) : OFFLINE" -ForegroundColor DarkGray
        return
    }

    $localCred = New-Object System.Management.Automation.PSCredential ("$ip\admin", $clientAdminPass)
    try {
        $results = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            $targetNames = @("Admin", "Student", "Exam")
            $adminMembers = Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue
            $adminSids = @($adminMembers | ForEach-Object { $_.SID.Value })
            $adminNames = @($adminMembers | ForEach-Object { $_.Name })
            $allUsers = @(Get-LocalUser -ErrorAction SilentlyContinue)

            foreach ($target in $targetNames) {
                $u = $allUsers | Where-Object { $_.Name -eq $target } | Select-Object -First 1
                if (-not $u) {
                    [PSCustomObject]@{
                        UserName = $target
                        Role     = "MISSING"
                        State    = "NOT FOUND"
                    }
                } else {
                    $isAdmin = ($adminSids -contains $u.SID.Value) -or
                               ($adminNames -contains "$($env:COMPUTERNAME)\$($u.Name)") -or
                               ($adminNames -contains $u.Name)

                    [PSCustomObject]@{
                        UserName = $u.Name
                        Role     = if ($isAdmin) { "ADMINISTRATOR" } else { "STANDARD USER" }
                        State    = if ($u.Enabled) { "ENABLED" } else { "DISABLED" }
                    }
                }
            }
        } -ErrorAction Stop

        Write-Host "`n$pcName ($ip)" -ForegroundColor Cyan

        foreach ($entry in @($results)) {
            if ($entry.Role -eq "MISSING") {
                Write-Host "   - $($entry.UserName) | MISSING" -ForegroundColor DarkYellow
                continue
            }

            $roleColor = if ($entry.Role -eq "ADMINISTRATOR") { "Red" } else { "Green" }
            $stateColor = if ($entry.State -eq "ENABLED") { "White" } else { "DarkGray" }

            Write-Host "   - " -NoNewline
            Write-Host "$($entry.UserName)" -NoNewline -ForegroundColor Yellow
            Write-Host " | " -NoNewline
            Write-Host "$($entry.Role)" -NoNewline -ForegroundColor $roleColor
            Write-Host " | " -NoNewline
            Write-Host "$($entry.State)" -ForegroundColor $stateColor
        }
    } catch {
        Write-Host "`n$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor DarkYellow
    }
}