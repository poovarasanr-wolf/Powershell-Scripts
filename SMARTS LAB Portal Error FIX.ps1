# 1. Trust the target IP range for WinRM
Set-Item WSMan:\localhost\Client\TrustedHosts -Value "172.16.9.*" -Force

# 2. Set up the remote Admin credentials
$Pass = ConvertTo-SecureString "smarts" -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ("Admin", $Pass)

$Targets = 2..71 | ForEach-Object { "172.16.9.$_" }

foreach ($IP in $Targets) {
    if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
        Write-Host "$IP : OFFLINE or unreachable" -ForegroundColor DarkGray
        continue
    }

    try {
        $Result = Invoke-Command -ComputerName $IP -Credential $Cred -Authentication Negotiate -ScriptBlock {
            $Paths = @(
                "$env:ProgramFiles\SMARTS LAB Portal\resources\app\nativefier.json",
                "C:\Users\Admin\AppData\Local\Programs\SMARTS LAB Portal\resources\app\nativefier.json",
                "C:\Users\student\AppData\Local\Programs\SMARTS LAB Portal\resources\app\nativefier.json"
            )

            # Create UTF-8 encoding WITHOUT Byte Order Mark (BOM)
            $Utf8NoBom = New-Object System.Text.UTF8Encoding $false
            $Updated = $false

            foreach ($Path in $Paths) {
                if (Test-Path $Path) {
                    # Read file cleanly (automatically strips any existing BOM)
                    $RawText = [System.IO.File]::ReadAllText($Path)
                    $Config = $RawText | ConvertFrom-Json

                    # Update property
                    $Config | Add-Member -NotePropertyName "disableOldBuildWarning" -NotePropertyValue $true -Force

                    # Convert back to JSON and write WITHOUT BOM
                    $JsonOutput = $Config | ConvertTo-Json -Depth 10
                    [System.IO.File]::WriteAllText($Path, $JsonOutput, $Utf8NoBom)
                    $Updated = $true
                }
            }

            if ($Updated) { return "FIXED JSON (UTF-8 No BOM)" } else { return "FILE NOT FOUND" }
        } -ErrorAction Stop

        Write-Host "$IP : $Result" -ForegroundColor Green
    }
    catch {
        Write-Host "$IP : ERROR ($($_.Exception.Message))" -ForegroundColor Red
    }
}
