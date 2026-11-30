#Requires -Version 7.5
. (Join-Path $PSScriptRoot '../src/Common.ps1')

function Assert-Equal($Actual, $Expected) {
    if ($Actual -cne $Expected) { throw "Expected [$Expected], got [$Actual]." }
}

function Invoke-Hidden([string]$Executable, [string]$Arguments, [string]$InputText = '') {
    $start = [Diagnostics.ProcessStartInfo]::new($Executable, $Arguments)
    $start.WorkingDirectory = $lab
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    [void]$start.Environment.Remove('PSExecutionPolicyPreference')
    $process = [Diagnostics.Process]::Start($start)
    try {
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        $process.StandardInput.Write($InputText)
        $process.StandardInput.Close()
        if (!$process.WaitForExit(20000)) {
            $process.Kill($true)
            throw 'Policy fixture timed out.'
        }
        @{ Code = $process.ExitCode; Text = ($out.Result + $err.Result).Trim() }
    } finally { $process.Dispose() }
}

$lab = New-PrivateRoot (Join-Path $env:TEMP ("uc-policy-user's-" + [guid]::NewGuid().ToString('N')))
try {
    $baseline = Get-ExecutionPolicy -List | ConvertTo-Json -Compress
    $settings = Join-Path $lab 'policy-test.json'
    $managed = @{ PowerShellPolicies = @{ ScriptExecution = @{ EnableScripts = $false } } }
    $restricted = @{ 'Microsoft.PowerShell:ExecutionPolicy' = 'Restricted' }
    $remoteSigned = @{ 'Microsoft.PowerShell:ExecutionPolicy' = 'RemoteSigned' }
    $zone = "[ZoneTransfer]`r`nZoneId=3"
    $repo = Join-Path $PSScriptRoot '..'
    $app = Join-Path $lab 'src'
    [void][IO.Directory]::CreateDirectory($app)

    # Use private settings per test process with the real Setup.cmd policy decision.
    $setup = [IO.File]::ReadAllText((Join-Path $repo 'Setup.cmd'))
    $entry = '& $shell -NoLogo -NoProfile -Command $entry'
    if (!$setup.Contains($entry)) { throw 'The test could not select private PowerShell settings in Setup.cmd.' }
    $setupWithSettings = $setup.Replace($entry,
        '& $shell -NoLogo -NoProfile -SettingsFile (Join-Path $env:UPDATER_SETUP_DIR ''policy-test.json'') -Command $entry')
    [IO.File]::WriteAllText((Join-Path $lab 'Setup.cmd'), $setupWithSettings)
    $setupScript = Join-Path $app 'Setup.ps1'
    [IO.File]::WriteAllText($setupScript, @'
param([switch]$Guided, [switch]$AllowDefaultRemoteSigned)
if (!$Guided) { exit 45 }
Write-Output "Guided/$((Get-ExecutionPolicy -Scope Process))/$AllowDefaultRemoteSigned"
exit 0
'@)
    $cmd = Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
    Write-Json $settings $remoteSigned
    Assert-Equal (Invoke-Hidden $cmd '/d /c Setup.cmd').Text 'Guided/Undefined/False'
    Write-Json $settings @{}
    $declined = Invoke-Hidden $cmd '/d /c Setup.cmd' "n`r`n"
    Assert-Equal $declined.Code 0
    if ($declined.Text -match 'Guided/') { throw 'Setup ran without explicit policy consent.' }
    $accepted = Invoke-Hidden $cmd '/d /c Setup.cmd' "y`r`n"
    Assert-Equal $accepted.Code 0
    if ($accepted.Text -notmatch 'Guided/RemoteSigned/True') { throw $accepted.Text }
    Write-Json $settings $restricted
    $blocked = Invoke-Hidden $cmd '/d /c Setup.cmd' "y`r`n"
    Assert-Equal $blocked.Code 1
    if ($blocked.Text -notmatch 'configured PowerShell policy' -or $blocked.Text -match 'Guided/') { throw $blocked.Text }
    Write-Json $settings $managed
    $blocked = Invoke-Hidden $cmd '/d /c Setup.cmd' "y`r`n"
    Assert-Equal $blocked.Code 1
    if ($blocked.Text -notmatch 'administrator' -or $blocked.Text -match 'Guided/') { throw $blocked.Text }

    Write-Json $settings $remoteSigned
    $dependency = Join-Path $app 'Dependency.ps1'
    [IO.File]::WriteAllText($dependency, 'throw "Fixture dependency ran"')
    Set-Content -LiteralPath $dependency -Stream Zone.Identifier -Value $zone
    $marked = Invoke-Hidden $cmd '/d /c Setup.cmd'
    Assert-Equal $marked.Code 1
    if ($marked.Text -notmatch 'Properties, select Unblock' -or $marked.Text -match 'Guided/') { throw $marked.Text }
    Assert-Equal (Get-Content -LiteralPath $dependency -Stream Zone.Identifier -Raw).Trim() $zone
    Write-Output 'PASS Setup honors configured policy, requires consent for the unconfigured default, and detects download marks on companion scripts'

    $workerScript = Join-Path $app 'Update.ps1'
    $probe = Join-Path $app 'Probe.ps1'
    [IO.File]::WriteAllText($workerScript, @'
param($Payload, [switch]$Dispatch, [switch]$Interactive, [switch]$ExtensionActions)
if ($Payload -cne 'fixture' -or (!$Dispatch -and !($Interactive -and $ExtensionActions))) { exit 44 }
& ([Environment]::ProcessPath) -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Probe.ps1')
exit $LASTEXITCODE
'@)
    [IO.File]::WriteAllText($probe, 'Write-Output "Probe/$(Get-ExecutionPolicy -Scope Process)"; exit 42')
    $source = Join-Path $lab 'WorkerArgumentsFixture.cs'
    [IO.File]::WriteAllText($source, @'
using System;
internal static class WorkerArgumentsFixture {
    public static void Main(string[] args) {
        Console.WriteLine(Launcher.WorkerArguments(args[0], "fixture",
            args[1] == "quiet", true, args[2] == "approved"));
    }
}
'@)
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
    $fixture = Join-Path $lab 'PolicyWorker.exe'
    $compileArgs = @('/nologo','/main:WorkerArgumentsFixture','/reference:System.Windows.Forms.dll',
        '/reference:System.Web.Extensions.dll',"/out:$fixture",(Join-Path $repo 'src/Launcher.cs'),$source)
    & $compiler @compileArgs
    if ($LASTEXITCODE) { throw 'Could not compile launcher policy fixture.' }
    function Invoke-Fixture($Policy, [string]$Mode, [string]$Consent) {
        Write-Json $settings $Policy
        $command = & $fixture $workerScript $Mode $Consent
        Invoke-Hidden ([Environment]::ProcessPath) "-SettingsFile `"$settings`" $command"
    }
    Assert-Equal (Invoke-Fixture @{} quiet absent).Code 30
    $scoped = Invoke-Fixture @{} quiet approved
    Assert-Equal $scoped.Code 42
    Assert-Equal $scoped.Text 'Probe/RemoteSigned'
    Assert-Equal (Invoke-Fixture @{} visible approved).Code 42
    Assert-Equal (Invoke-Fixture $restricted quiet approved).Code 31
    Assert-Equal (Invoke-Fixture $managed quiet approved).Code 31
    $ordinary = Invoke-Fixture $remoteSigned quiet absent
    Assert-Equal $ordinary.Code 42
    Assert-Equal $ordinary.Text 'Probe/Undefined'
    Set-Content -LiteralPath $workerScript -Stream Zone.Identifier -Value $zone
    Assert-Equal (Invoke-Fixture @{} quiet approved).Code 31
    Assert-Equal (Invoke-Fixture $remoteSigned quiet absent).Code 31
    Assert-Equal (Get-Content -LiteralPath $workerScript -Stream Zone.Identifier -Raw).Trim() $zone
    Assert-Equal (Get-ExecutionPolicy -List | ConvertTo-Json -Compress) $baseline
    Write-Output 'PASS installed launcher dispatch, visible arguments, child PowerShell inheritance, managed policy and RemoteSigned file authorization'
} finally {
    Assert-PrivateRoot $lab
    if ([IO.Path]::GetDirectoryName($lab) -ine [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($env:TEMP)) -or
        [IO.Path]::GetFileName($lab) -cnotmatch "^uc-policy-user's-[a-f0-9]{32}$") { throw 'Unexpected policy test directory.' }
    Remove-Item -LiteralPath $lab -Recurse -Force
}
