$ClientUsername = "admin"
$ClientPassword = "smarts"
$SecurePass = ConvertTo-SecureString $ClientPassword -AsPlainText -Force
$Cred = New-Object System.Management.Automation.PSCredential ($ClientUsername, $SecurePass)

$LabIPs = @()
1..71 | ForEach-Object {
    if ($_ -eq 1) { $LabIPs += "172.16.9.71" } else { $LabIPs += "172.16.9.$_" }
}
$LabIPs = $LabIPs | Select-Object -Unique

$ThreeGccPaths = @(
    "C:\msys64\mingw64\bin",
    "C:\mingw64\bin",
    "C:\MinGW\bin"
)

$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "Setting all 3 GCC paths in System and Student PATH (no duplicates)..." -ForegroundColor Cyan

$WorkerScript = {
    param($IP, $Cred, $TargetPaths)

    if (-not (Test-Connection -ComputerName $IP -Count 1 -Quiet)) {
        return [PSCustomObject]@{ IP = $IP; Status = "Offline"; SystemPath = "N/A"; StudentPath = "N/A" }
    }

    try {
        $Session = New-PSSession -ComputerName $IP -Credential $Cred -ErrorAction Stop

        $Res = Invoke-Command -Session $Session -ArgumentList (,$TargetPaths) -ScriptBlock {
            param($Paths)

            function Set-DeduplicatedPaths {
                param(
                    [Microsoft.Win32.RegistryKey]$SubKey,
                    [string[]]$NewPaths
                )
                $Raw = $SubKey.GetValue("Path", "", [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                $ExistingEntries = @($Raw -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

                $TargetMap = @{}
                foreach ($P in $NewPaths) {
                    $NormP = $P.Trim().TrimEnd('\').ToLowerInvariant()
                    $TargetMap[$NormP] = $P.Trim()
                }

                $Seen = @{}
                $FinalList = @()

                # Override existing matching entries in place and skip duplicates
                foreach ($Entry in $ExistingEntries) {
                    $CleanEntry = $Entry.Trim()
                    $NormEntry = $CleanEntry.TrimEnd('\').ToLowerInvariant()

                    if ($Seen.ContainsKey($NormEntry)) {
                        continue
                    }
                    $Seen[$NormEntry] = $true

                    if ($TargetMap.ContainsKey($NormEntry)) {
                        $FinalList += $TargetMap[$NormEntry]
                    } else {
                        $FinalList += $CleanEntry
                    }
                }

                # Append any of the 3 paths not already present
                foreach ($P in $NewPaths) {
                    $CleanP = $P.Trim()
                    $NormP = $CleanP.TrimEnd('\').ToLowerInvariant()
                    if (-not $Seen.ContainsKey($NormP)) {
                        $Seen[$NormP] = $true
                        $FinalList += $CleanP
                    }
                }

                $NewRaw = $FinalList -join ';'
                if ($NewRaw -ne $Raw) {
                    $SubKey.SetValue("Path", $NewRaw, [Microsoft.Win32.RegistryValueKind]::ExpandString)
                    return "Updated (3/3 Set)"
                }
                return "Already Set (No Duplicates)"
            }

            # 1. Update System Environment Variable (Machine PATH)
            $SysKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SYSTEM\CurrentControlSet\Control\Session Manager\Environment", $true)
            $SysResult = Set-DeduplicatedPaths -SubKey $SysKey -NewPaths $Paths
            $SysKey.Close()

            # 2. Update 'student' User Environment Variable (User PATH)
            $StudentUser = Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount=True AND Name='student'" -ErrorAction SilentlyContinue
            $StuResult = "Student Account Missing"

            if ($StudentUser) {
                $SID = $StudentUser.SID
                $LoadedKey = [Microsoft.Win32.Registry]::Users.OpenSubKey("$SID\Environment", $true)

                if ($null -ne $LoadedKey) {
                    $StuResult = (Set-DeduplicatedPaths -SubKey $LoadedKey -NewPaths $Paths) + " [Logged In]"
                    $LoadedKey.Close()
                } else {
                    $ProfKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$SID", $false)
                    $ProfPath = if ($ProfKey) { $ProfKey.GetValue("ProfileImagePath", "") } else { "" }
                    if ($ProfKey) { $ProfKey.Close() }

                    $DatFile = if ($ProfPath) { Join-Path $ProfPath "NTUSER.DAT" } else { "" }
                    if ($DatFile -and (Test-Path $DatFile)) {
                        $Hive = "SMARTS_StudentEnv"
                        & reg.exe unload "HKU\$Hive" 2>&1 | Out-Null
                        & reg.exe load "HKU\$Hive" "$DatFile" 2>&1 | Out-Null

                        if ($LASTEXITCODE -eq 0) {
                            $OffKey = [Microsoft.Win32.Registry]::Users.CreateSubKey("$Hive\Environment")
                            $StuResult = (Set-DeduplicatedPaths -SubKey $OffKey -NewPaths $Paths) + " [Offline Hive]"
                            $OffKey.Close()
                            $OffKey = $null

                            [GC]::Collect()
                            [GC]::WaitForPendingFinalizers()
                            & reg.exe unload "HKU\$Hive" 2>&1 | Out-Null
                        } else {
                            $StuResult = "NTUSER.DAT Load Error"
                        }
                    } else {
                        $StuResult = "No Profile Folder Yet"
                    }
                }
            }

            # 3. Notify Windows Explorer of environment changes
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
                SystemPath  = $SysResult
                StudentPath = $StuResult
            }
        }

        Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
        return [PSCustomObject]@{ IP = $IP; Status = "Online"; SystemPath = $Res.SystemPath; StudentPath = $Res.StudentPath }
    } catch {
        return [PSCustomObject]@{ IP = $IP; Status = "WinRM Error"; SystemPath = $_.Exception.Message.Split("`n")[0]; StudentPath = "Error" }
    }
}

$Pool = [runspacefactory]::CreateRunspacePool(1, 35)
$Pool.Open()

$Jobs = foreach ($IP in $LabIPs) {
    $PS = [powershell]::Create().AddScript($WorkerScript).AddArgument($IP).AddArgument($Cred).AddArgument($ThreeGccPaths)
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

Write-Host "`n================ 3-PATH UPDATE SUMMARY ================" -ForegroundColor Cyan
Write-Host "Time Elapsed : $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2)) seconds" -ForegroundColor Cyan
Write-Host "Online PCs   : $(@($Report | Where-Object { $_.Status -eq 'Online' }).Count)" -ForegroundColor Green
Write-Host "Offline PCs  : $(@($Report | Where-Object { $_.Status -eq 'Offline' }).Count)" -ForegroundColor DarkGray

$Report | Format-Table -AutoSize