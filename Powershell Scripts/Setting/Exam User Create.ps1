$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$examPass        = ConvertTo-SecureString "exam@311" -AsPlainText -Force
Write-Host "Creating 'Exam' standard user across all 70 client PCs..." -ForegroundColor Cyan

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
        $result = Invoke-Command -ComputerName $ip -Credential $localCred -ArgumentList $examPass -ScriptBlock {
            param($secPass)

            $existing = Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq "Exam" }
            if ($existing) {
                Set-LocalUser -InputObject $existing `
                              -Password $secPass `
                              -PasswordNeverExpires $true `
                              -UserMayNotChangePassword $true `
                              -ErrorAction Stop
                if (-not $existing.Enabled) {
                    Enable-LocalUser -InputObject $existing -ErrorAction Stop
                }
                Add-LocalGroupMember -Group "Users" -Member $existing.Name -ErrorAction SilentlyContinue
                return "ALREADY_EXISTS_UPDATED"
            }

            New-LocalUser -Name "Exam" `
                          -Password $secPass `
                          -FullName "Exam" `
                          -Description "Lab Exam Account" `
                          -PasswordNeverExpires `
                          -UserMayNotChangePassword `
                          -ErrorAction Stop | Out-Null

            Add-LocalGroupMember -Group "Users" -Member "Exam" -ErrorAction SilentlyContinue
            return "CREATED_STANDARD_ENABLED"
        } -ErrorAction Stop

        Write-Host "$pcName ($ip) : $result (Exam | Standard | NeverExpires | CannotChange)" -ForegroundColor Green
    } catch {
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}