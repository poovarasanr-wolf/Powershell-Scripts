$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..71 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}
$LabIPs = $LabIPs | Select-Object -Unique

$PathsToAdd = @(
    "C:\Flex Windows",
    "C:\Flex Windows\Bison\bin",
    "C:\Flex Windows\gcc\bin",
    "C:\Flex Windows\Lex\bin"
)

$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "Adding Flex/Bison/GCC/Lex paths to System and Student PATH across $($LabIPs.Count) PCs..." -ForegroundColor Cyan

$WorkerScript = {
    param($IP, $Cred, $TargetPaths)

    if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
        return [PSCustomObject]@{ IP = $IP; Status = "Offline"; SystemPath = "N/A"; StudentPath = "N/A" }
    }

    try {
        $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop

        $Res = Invoke-Command -Session $Session -ArgumentList (,$TargetPaths) -ScriptBlock {
            param($Paths)

            function Add-PathsToSubKey {
                param(
                    [Microsoft.Win32.RegistryKey]$SubKey,
                    [string[]]$NewPaths
                )
                $CurrentRaw = $SubKey.GetValue("Path", "", [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                $Entries = @()
                if (-not [string]::IsNullOrWhiteSpace($CurrentRaw)) {
                    $Entries = @($CurrentRaw -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                }

                $Normalized = @($Entries | ForEach-Object { $_.Trim().TrimEnd('\').ToLowerInvariant() })
                $Added = 0

                foreach ($Item in $NewPaths) {
                    $Clean = $Item.Trim()
                    $Norm = $Clean.TrimEnd('\').ToLowerInvariant()
                    if ($Normalized -notcontains $Norm) {
                        $Entries += $Clean
                        $Normalized += $Norm
                        $Added++
                    }
                }

                if ($Added -gt 0) {
                    $SubKey.SetValue("Path", ($Entries -join ';'), [Microsoft.Win32.RegistryValueKind]::ExpandString)
                }
                return $Added
            }

            # 1. Update System Environment Variable (Machine PATH)
            $SysKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SYSTEM\CurrentControlSet\Control\Session Manager\Environment", $true)
            $SysAdded = Add-PathsToSubKey -SubKey $SysKey -NewPaths $Paths
            $SysKey.Close()
            $SysStatus = if ($SysAdded -gt 0) { "Added $SysAdded" } else { "Already Present" }

            # 2. Update 'student' User Environment Variable (User PATH)
            $StudentUser = Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount=True AND Name='student'" -ErrorAction SilentlyContinue
            $StudentStatus = "Student User Not Found"

            if ($StudentUser) {
                $SID = $StudentUser.SID
                $LoadedEnvKey = [Microsoft.Win32.Registry]::Users.OpenSubKey("$SID\Environment", $true)

                if ($null -ne $LoadedEnvKey) {
                    $StuAdded = Add-PathsToSubKey -SubKey $LoadedEnvKey -NewPaths $Paths
                    $LoadedEnvKey.Close()
                    $StudentStatus = if ($StuAdded -gt 0) { "Added $StuAdded (Logged In)" } else { "Already Present (Logged In)" }
                } else {
                    $ProfileKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$SID", $false)
                    $ProfilePath = if ($ProfileKey) { $ProfileKey.GetValue("ProfileImagePath", "") } else { "" }
                    if ($ProfileKey) { $ProfileKey.Close() }

                    $NtUserDat = if ($ProfilePath) { Join-Path $ProfilePath "NTUSER.DAT" } else { "" }

                    if ($NtUserDat -and (Test-Path $NtUserDat)) {
                        $TempHive = "SMARTS_StudentHive"
                        & reg.exe unload "HKU\$TempHive" 2>&1 | Out-Null
                        & reg.exe load "HKU\$TempHive" "$NtUserDat" 2>&1 | Out-Null

                        if ($LASTEXITCODE -eq 0) {
                            $OfflineEnvKey = [Microsoft.Win32.Registry]::Users.CreateSubKey("$TempHive\Environment")
                            $StuAdded = Add-PathsToSubKey -SubKey $OfflineEnvKey -NewPaths $Paths
                            $OfflineEnvKey.Close()
                            $OfflineEnvKey = $null

                            [GC]::Collect()
                            [GC]::WaitForPendingFinalizers()
                            & reg.exe unload "HKU\$TempHive" 2>&1 | Out-Null

                            $StudentStatus = if ($StuAdded -gt 0) { "Added $StuAdded (Offline Hive)" } else { "Already Present (Offline Hive)" }
                        } else {
                            $StudentStatus = "NTUSER.DAT Load Error"
                        }
                    } else {
                        $StudentStatus = "No Profile Folder Yet (Inherits System)"
                    }
                }
            }

            # 3. Notify Windows Explorer of environment variable updates
            if (-not ("Win32.NativeMethods" -as [type])) {
                Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition @"
                    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
                    public static extern IntPtr SendMessageTimeout(
                        IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam,
                        uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
"@
            }
            $result = [UIntPtr]::Zero
            [Win32.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, "Environment", 2, 5000, [ref]$result) | Out-Null

            [PSCustomObject]@{
                SystemPath  = $SysStatus
                StudentPath = $StudentStatus
            }
        }

        Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
        return [PSCustomObject]@{ IP = $IP; Status = "Updated"; SystemPath = $Res.SystemPath; StudentPath = $Res.StudentPath }
    } catch {
        return [PSCustomObject]@{ IP = $IP; Status = "WinRM Error"; SystemPath = $_.Exception.Message.Split("`n")[0]; StudentPath = "Error" }
    }
}

$RunspacePool = [runspacefactory]::CreateRunspacePool(1, 35)
$RunspacePool.Open()

$Jobs = foreach ($IP in $LabIPs) {
    $PS = [powershell]::Create().AddScript($WorkerScript).AddArgument($IP).AddArgument($Cred).AddArgument($PathsToAdd)
    $PS.RunspacePool = $RunspacePool
    [PSCustomObject]@{ Pipe = $PS; Handle = $PS.BeginInvoke() }
}

$Report = foreach ($Job in $Jobs) {
    $Job.Pipe.EndInvoke($Job.Handle)
    $Job.Pipe.Dispose()
}

$RunspacePool.Close()
$RunspacePool.Dispose()
$Stopwatch.Stop()

Write-Host "`n================ ENVIRONMENT PATH UPDATE SUMMARY ================" -ForegroundColor Cyan
Write-Host "Time Elapsed : $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2)) seconds" -ForegroundColor Cyan
Write-Host "Updated PCs  : $(($Report | Where-Object { $_.Status -eq 'Updated' }).Count)" -ForegroundColor Green
Write-Host "Offline PCs  : $(($Report | Where-Object { $_.Status -eq 'Offline' }).Count)" -ForegroundColor DarkGray

$Report | Format-Table -AutoSize