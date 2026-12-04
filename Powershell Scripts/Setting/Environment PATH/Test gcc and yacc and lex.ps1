$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..71 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}
$LabIPs = $LabIPs | Select-Object -Unique

$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "Testing gcc, flex, and bison --version in student cmd environment across $($LabIPs.Count) PCs..." -ForegroundColor Cyan

$WorkerScript = {
    param($IP, $Cred)

    if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
        return [PSCustomObject]@{
            IP             = $IP
            Status         = "Offline"
            StudentState   = "N/A"
            GCC            = "N/A"
            Flex           = "N/A"
            Bison          = "N/A"
            ActiveGccPath  = "N/A"
        }
    }

    try {
        $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop

        $Res = Invoke-Command -Session $Session -ScriptBlock {
            # 1. Read System PATH
            $SysKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SYSTEM\CurrentControlSet\Control\Session Manager\Environment", $false)
            $RawSysPath = if ($SysKey) { $SysKey.GetValue("Path", "", [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } else { "" }
            if ($SysKey) { $SysKey.Close() }
            $ExpandedSysPath = [Environment]::ExpandEnvironmentVariables($RawSysPath)

            # 2. Read 'student' User PATH (Logged-in hive or offline NTUSER.DAT)
            $StudentUser = Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount=True AND Name='student'" -ErrorAction SilentlyContinue
            $RawStuPath = ""
            $StudentState = "No Student User"
            $StudentProfileDir = "C:\Users\Student"

            if ($StudentUser) {
                $SID = $StudentUser.SID
                $ProfKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$SID", $false)
                if ($ProfKey) {
                    $SavedProf = $ProfKey.GetValue("ProfileImagePath", "")
                    if (-not [string]::IsNullOrWhiteSpace($SavedProf)) { $StudentProfileDir = $SavedProf }
                    $ProfKey.Close()
                }

                $LoadedKey = [Microsoft.Win32.Registry]::Users.OpenSubKey("$SID\Environment", $false)
                if ($null -ne $LoadedKey) {
                    $RawStuPath = $LoadedKey.GetValue("Path", "", [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    $LoadedKey.Close()
                    $StudentState = "Logged In"
                } else {
                    $DatFile = Join-Path $StudentProfileDir "NTUSER.DAT"
                    if (Test-Path $DatFile) {
                        $Hive = "SMARTS_TestCmdHive"
                        & reg.exe unload "HKU\$Hive" 2>&1 | Out-Null
                        & reg.exe load "HKU\$Hive" "$DatFile" 2>&1 | Out-Null

                        if ($LASTEXITCODE -eq 0) {
                            $OffKey = [Microsoft.Win32.Registry]::Users.OpenSubKey("$Hive\Environment", $false)
                            if ($OffKey) {
                                $RawStuPath = $OffKey.GetValue("Path", "", [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                                $OffKey.Close()
                                $OffKey = $null
                            }
                            [GC]::Collect()
                            [GC]::WaitForPendingFinalizers()
                            & reg.exe unload "HKU\$Hive" 2>&1 | Out-Null
                            $StudentState = "Offline Hive"
                        } else {
                            $StudentState = "Hive Load Error"
                        }
                    } else {
                        $StudentState = "No Profile Folder"
                    }
                }
            }

            # Expand %USERPROFILE% specifically for the student account
            $StuPathResolved = $RawStuPath -ireplace '%USERPROFILE%', $StudentProfileDir
            $ExpandedStuPath = [Environment]::ExpandEnvironmentVariables($StuPathResolved)

            # Exact PATH Windows assigns to a new student cmd.exe or terminal window
            $StudentTerminalPath = "$ExpandedSysPath;$ExpandedStuPath"

            function Invoke-StudentCmdTest {
                param(
                    [string]$CmdLine,
                    [string]$CustomPath
                )
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = "cmd.exe"
                $psi.Arguments = "/c `"$CmdLine 2>&1`""
                $psi.RedirectStandardOutput = $true
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $psi.EnvironmentVariables["Path"] = $CustomPath

                $proc = [System.Diagnostics.Process]::Start($psi)
                $output = $proc.StandardOutput.ReadToEnd()
                $proc.WaitForExit()

                $firstLine = ($output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
                return [PSCustomObject]@{
                    ExitCode  = $proc.ExitCode
                    FirstLine = if ($firstLine) { $firstLine.Trim() } else { "" }
                }
            }

            $GccTest   = Invoke-StudentCmdTest -CmdLine "gcc --version"   -CustomPath $StudentTerminalPath
            $FlexTest  = Invoke-StudentCmdTest -CmdLine "flex --version"  -CustomPath $StudentTerminalPath
            $BisonTest = Invoke-StudentCmdTest -CmdLine "bison --version" -CustomPath $StudentTerminalPath
            $WhereGcc  = Invoke-StudentCmdTest -CmdLine "where gcc"       -CustomPath $StudentTerminalPath

            function Format-VersionResult {
                param($TestObj)
                if ($TestObj.ExitCode -eq 0) {
                    if ($TestObj.FirstLine -match '(\d+\.\d+(?:\.\d+)?)') {
                        return "PASS ($($Matches[1]))"
                    }
                    return "PASS"
                }
                return "FAIL"
            }

            [PSCustomObject]@{
                StudentState  = $StudentState
                GCC           = Format-VersionResult -TestObj $GccTest
                Flex          = Format-VersionResult -TestObj $FlexTest
                Bison         = Format-VersionResult -TestObj $BisonTest
                ActiveGccPath = if ($WhereGcc.ExitCode -eq 0) { $WhereGcc.FirstLine } else { "Not Found" }
            }
        }

        Remove-PSSession -Session $Session -ErrorAction SilentlyContinue

        return [PSCustomObject]@{
            IP            = $IP
            Status        = "Online"
            StudentState  = $Res.StudentState
            GCC           = $Res.GCC
            Flex          = $Res.Flex
            Bison         = $Res.Bison
            ActiveGccPath = $Res.ActiveGccPath
        }
    } catch {
        return [PSCustomObject]@{
            IP            = $IP
            Status        = "WinRM Error"
            StudentState  = "Error"
            GCC           = "Error"
            Flex          = "Error"
            Bison         = "Error"
            ActiveGccPath = $_.Exception.Message.Split("`n")[0]
        }
    }
}

$Pool = [runspacefactory]::CreateRunspacePool(1, 35)
$Pool.Open()

$Jobs = foreach ($IP in $LabIPs) {
    $PS = [powershell]::Create().AddScript($WorkerScript).AddArgument($IP).AddArgument($Cred)
    $PS.RunspacePool = $Pool
    [PSCustomObject]@{ Pipe = $PS; Handle = $PS.BeginInvoke() }
}

$Report = foreach ($Job in $Jobs) {
    $Job.Pipe.EndInvoke($Job.Handle)
    $Job.Pipe.Dispose()
}

$Pool.Close()
$Pool.Dispose()
$Stopwatch.Stop()

$AllPassed = @($Report | Where-Object { $_.GCC -like "PASS*" -and $_.Flex -like "PASS*" -and $_.Bison -like "PASS*" }).Count
$AnyFailed = @($Report | Where-Object { $_.Status -eq "Online" -and ($_.GCC -eq "FAIL" -or $_.Flex -eq "FAIL" -or $_.Bison -eq "FAIL") }).Count
$Offline   = @($Report | Where-Object { $_.Status -eq "Offline" }).Count

Write-Host "`n================ STUDENT CMD COMPILER TEST SUMMARY ================" -ForegroundColor Cyan
Write-Host "Time Elapsed               : $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2)) seconds" -ForegroundColor Cyan
Write-Host "Total PCs Checked          : $($Report.Count)"
Write-Host "All 3 Commands Passed      : $AllPassed" -ForegroundColor Green
Write-Host "Any Command Failed         : $AnyFailed" -ForegroundColor $(if ($AnyFailed -gt 0) { "Red" } else { "Green" })
Write-Host "Offline PCs                : $Offline" -ForegroundColor DarkGray

$Report | Format-Table -AutoSize