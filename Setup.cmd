@echo off
setlocal DisableDelayedExpansion
set "PSModulePath="
set "UPDATER_SETUP_DIR=%~dp0"
set "UPDATER_WINDOWS_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "UPDATER_WINDOWS_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
"%UPDATER_WINDOWS_PS%" -NoLogo -NoProfile -Command ^
 "$ErrorActionPreference = 'Stop'; try {" ^
 "  $script = Join-Path $env:UPDATER_SETUP_DIR 'src\Setup.ps1';" ^
 "  if (!(Test-Path -LiteralPath $script -PathType Leaf)) { throw 'Extract All from the reviewed source ZIP, then open Setup in the extracted folder.' }" ^
 "  if ($env:UPDATER_SETUP_DIR -notmatch '^[A-Za-z]:\\') { throw 'Extract the reviewed source ZIP to a folder on a local Windows drive.' }" ^
 "  $scripts = @(Get-ChildItem -LiteralPath (Split-Path -LiteralPath $script) -Filter '*.ps1' -File);" ^
 "  if (Get-Item -LiteralPath $scripts.FullName -Stream Zone.Identifier -ErrorAction Ignore) {" ^
 "    throw 'Windows marked the extracted scripts as downloaded. After verifying the reviewed source ZIP, right-click the ZIP, choose Properties, select Unblock and Apply, then Extract All to a new local folder and reopen Setup.';" ^
 "  }" ^
 "  $native = [Environment]::GetEnvironmentVariable('PROCESSOR_ARCHITECTURE');" ^
 "  if ($native -notin 'AMD64','ARM64','x86' -or [Environment]::OSVersion.Version.Major -lt 10) { throw 'Setup requires supported x64, ARM64 or x86 Windows 10 or newer.' }" ^
 "  $installed = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'PowerShell\7\pwsh.exe';" ^
 "  $packages = @(Get-AppxPackage -Name Microsoft.PowerShell -ErrorAction SilentlyContinue | Where-Object { $_.PublisherId -eq '8wekyb3d8bbwe' -and $_.SignatureKind -eq 'Store' -and $_.Status -eq 'Ok' });" ^
 "  $shell = @(foreach ($path in @($installed) + @($packages | ForEach-Object { Join-Path $_.InstallLocation 'pwsh.exe' })) {" ^
 "    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { continue }" ^
 "    $file = Get-Item -LiteralPath $path; $signature = Get-AuthenticodeSignature -LiteralPath $path;" ^
 "    if ($signature.Status -eq 'Valid' -and $signature.SignerCertificate.GetNameInfo('SimpleName', $false) -eq 'Microsoft Corporation' -and" ^
 "      $file.VersionInfo.ProductName -eq 'PowerShell' -and $file.VersionInfo.ProductVersion -match '^(\d+\.\d+\.\d+)(?:[ +]|$)' -and" ^
 "      [version]$Matches[1] -ge [version]'7.5') { $file.FullName }" ^
 "  }) | Select-Object -First 1;" ^
 "  if (!$shell) {" ^
 "    Write-Host 'Install the current stable PowerShell (7.5 or newer) from Microsoft, then reopen Setup.';" ^
 "    Write-Host ('On the Microsoft page, choose the {0} Windows MSI, open it, and use the default location. You can also use the Microsoft Store link.' -f @{AMD64='x64'; ARM64='ARM64'; x86='x86'}[$native]);" ^
 "    if ((Read-Host 'Open Microsoft installation instructions? [y/N]').Trim() -ieq 'y') { Start-Process 'https://learn.microsoft.com/powershell/scripting/install/install-powershell-on-windows' }; exit 0" ^
 "  }" ^
 "  $entry = '$ErrorActionPreference = ''Stop''; $options = @{ Guided = $true }; ' +" ^
 "    'try { $policy = Get-ExecutionPolicy } catch { Write-Host ''PowerShell could not read its execution policy. Contact your administrator on a managed computer.''; exit 1 }; ' +" ^
 "    'if ($policy -eq ''Restricted'') { ' +" ^
 "    'if (@(Get-ExecutionPolicy -List | Where-Object ExecutionPolicy -ne ''Undefined'').Count) { ' +" ^
 "    'Write-Host ''A configured PowerShell policy blocks scripts. Contact your administrator on a managed computer.''; exit 1 }; ' +" ^
 "    'Write-Host ''PowerShell has no configured execution policy and defaults to Restricted. RemoteSigned still checks downloaded scripts. This option applies only to Setup and this updater, and leaves Windows and PowerShell settings in place.''; ' +" ^
 "    'if (([string](Read-Host ''Allow process-only RemoteSigned for this reviewed updater? [y/N]'')).Trim() -ine ''y'') { exit 0 }; ' +" ^
 "    'Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned -Force; $options.AllowDefaultRemoteSigned = $true }; ' +" ^
 "    'try { & (Join-Path $env:UPDATER_SETUP_DIR ''src\Setup.ps1'') @options; exit $LASTEXITCODE } ' +" ^
 "    'catch [System.Management.Automation.PSSecurityException] { Write-Host ''PowerShell blocked a setup script. Check the reviewed archive and its Windows download mark. For a configured signing policy, contact your administrator.''; exit 1 }';" ^
 "  & $shell -NoLogo -NoProfile -Command $entry; exit $LASTEXITCODE" ^
 "} catch { Write-Host $_.Exception.Message; exit 1 }"
if errorlevel 1 (
    echo Setup stopped. See the installation or recovery instructions in the README.
    pause
    exit /b 1
)
