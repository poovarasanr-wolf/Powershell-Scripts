$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force
Write-Host "Checking 'student' account privileges across all 70 IPs..." -ForegroundColor Cyan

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
        $status = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            $targetUser = "student"
            $isAdmin = Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue | 
                       Where-Object { $_.Name -like "*\$targetUser" -or $_.Name -eq $targetUser }
            if ($isAdmin) { return "ADMINISTRATOR" } else { return "STANDARD USER" }
        } -ErrorAction Stop

        if ($status -eq "ADMINISTRATOR") { Write-Host "$pcName ($ip) : $status (WARNING!)" -ForegroundColor Red } 
        else { Write-Host "$pcName ($ip) : $status" -ForegroundColor Green }
    } catch { Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor DarkYellow }
}