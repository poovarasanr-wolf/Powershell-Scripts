$clientAdminPass = ConvertTo-SecureString "smarts" -AsPlainText -Force

Write-Host "Securing 'student' accounts across all 70 IPs..." -ForegroundColor Cyan

1..70 | ForEach-Object {
    $pcNum = $_
    
    # --- FIX: Custom IP mapping for AB3-311-01 ---
    if ($pcNum -eq 1) {
        $ip = "172.16.9.71"
    } else {
        $ip = "172.16.9.$pcNum"
    }
    
    $pcName = "AB3-311-$("{0:D2}" -f $pcNum)"
    
    # 1. Ping Attempt with 5-Second Double-Check
    $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    if (-not $isOnline) {
        Start-Sleep -Seconds 5
        $isOnline = Test-Connection -ComputerName $ip -Count 1 -Quiet
    }

    if (-not $isOnline) {
        Write-Host "$pcName ($ip) : OFFLINE" -ForegroundColor DarkGray
        return
    }

    # 2. Connect and execute the demotion
    $localCred = New-Object System.Management.Automation.PSCredential ("$ip\admin", $clientAdminPass)

    try {
        $status = Invoke-Command -ComputerName $ip -Credential $localCred -ScriptBlock {
            $targetUser = "student"
            
            $isAdmin = Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue | 
                       Where-Object { $_.Name -like "*\$targetUser" -or $_.Name -eq $targetUser }
            
            if ($isAdmin) {
                Remove-LocalGroupMember -Group "Administrators" -Member $targetUser -ErrorAction Stop
                Add-LocalGroupMember -Group "Users" -Member $targetUser -ErrorAction SilentlyContinue
                return "DEMOTED TO STANDARD USER"
            } else {
                return "ALREADY STANDARD USER"
            }
        } -ErrorAction Stop

        if ($status -eq "DEMOTED TO STANDARD USER") {
            Write-Host "$pcName ($ip) : $status" -ForegroundColor Yellow
        } else {
            Write-Host "$pcName ($ip) : $status" -ForegroundColor Green
        }
    }
    catch {
        Write-Host "$pcName ($ip) : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}