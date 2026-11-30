#Requires -Version 7.5
. (Join-Path $PSScriptRoot '../src/Update.ps1')
. (Join-Path $PSScriptRoot '../src/GuidedSetup.ps1')
# Load only setup functions so every guided action uses the test root explicitly.
$setupSource = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../src'))
$setup = [Management.Automation.Language.Parser]::ParseFile((Join-Path $setupSource 'Setup.ps1'), [ref]$null, [ref]$null)
foreach ($definition in $setup.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] }) {
    . ([scriptblock]::Create($definition.Extent.Text.Replace('$PSScriptRoot', '$setupSource')))
}

function Assert-Equal($Actual, $Expected) {
    if ($Actual -cne $Expected) { throw "Expected [$Expected], got [$Actual]." }
}

function Assert-Fails([scriptblock]$Action, [string]$Reason) {
    try { & $Action | Out-Null }
    catch {
        if ($_.Exception.Message -notlike "*$Reason*") { throw }
        return
    }
    throw "Expected a failure containing $Reason."
}

function New-Plan([string]$Phase = 'Browser') {
    @{ Schema = 1; Phase = $Phase; Browser = 'Fresh'; Architecture = 'arm64'; Profile = 'Default'
        Choices = @{ Ubo = @{ Status = 'Declined' }; WebStoreHelper = @{ Status = 'Pending' } } }
}

function Write-Status { }
function Test-Case([string]$Name, [scriptblock]$Body) {
    & $Body
    Write-Output "PASS $Name"
}

$lab = New-PrivateRoot (Join-Path $env:TEMP ('uc-onboarding-tests-' + [guid]::NewGuid().ToString('N')))
try {
    Test-Case 'native Windows architecture and existing executable PE architecture' {
        Assert-Equal (Get-WindowsArchitecture) ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant())
        $path = Join-Path $lab 'architecture.exe'
        foreach ($item in @{ x86 = 0x14c; x64 = 0x8664; arm64 = 0xaa64 }.GetEnumerator()) {
            [byte[]]$header = [byte[]]::new(70)
            [BitConverter]::GetBytes([uint16]0x5a4d).CopyTo($header, 0)
            [BitConverter]::GetBytes([int]64).CopyTo($header, 60)
            [BitConverter]::GetBytes([int]0x4550).CopyTo($header, 64)
            [BitConverter]::GetBytes([uint16]$item.Value).CopyTo($header, 68)
            [IO.File]::WriteAllBytes($path, $header)
            Assert-Equal (Get-PeArchitecture $path) $item.Key
        }
        $header[68] = $header[69] = 0
        [IO.File]::WriteAllBytes($path, $header)
        Assert-Fails { Get-PeArchitecture $path } 'architecture is unsupported'
    }

    Test-Case 'browser discovery distinguishes fresh, registered, partial, and machine-wide layouts' {
        $directory = Join-Path $lab 'layouts'
        $config = @{ browserPath = Join-Path $directory 'Application\chrome.exe'
            userData = Join-Path $directory 'User Data'; architecture = 'arm64' }
        $flags = @{ Machine = $false; Registry = $false; Valid = $false }
        function Assert-StandardBrowserPath { }
        function Test-MachineChromium { $flags.Machine }
        function Test-ChromiumRegistration { $flags.Registry }
        function Assert-RegisteredInstall { if (!$flags.Valid) { throw 'bad registration' } }
        function Get-PeArchitecture { 'x86' }
        function Get-BrowserVersion { [version]'158.0.8127.88' }
        Assert-Equal (Get-GuidedBrowser $config).Kind 'Fresh'
        Assert-Equal (Get-GuidedBrowser $config).Architecture 'arm64'
        $flags.Registry = $true
        Assert-Fails { Get-GuidedBrowser $config } 'existing Chromium files, user data or registration'
        $flags.Registry = $false
        [void][IO.Directory]::CreateDirectory($config.userData)
        Assert-Fails { Get-GuidedBrowser $config } 'existing Chromium files, user data or registration'
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($config.browserPath))
        [IO.File]::WriteAllText($config.browserPath, 'fixture')
        Assert-Fails { Get-GuidedBrowser $config } 'bad registration'
        $flags.Valid = $true
        Assert-Equal (Get-GuidedBrowser $config).Kind 'Existing'
        Assert-Equal (Get-GuidedBrowser $config).Architecture 'x86'
        [IO.File]::WriteAllText((Join-Path ([IO.Path]::GetDirectoryName($config.browserPath)) 'new_chrome.exe'), 'partial')
        Assert-Fails { Get-GuidedBrowser $config } 'partial Chromium installation'
        $flags.Machine = $true
        Assert-Fails { Get-GuidedBrowser $config } 'machine-wide Chromium'
    }

    Test-Case 'prerequisite, installation and trust consent keep choices independent' {
        $config = @{ userData = Join-Path $lab 'unused-data'; architecture = 'arm64' }
        $browser = @{ Kind = 'Fresh'; Architecture = 'arm64' }
        $answers = [Collections.Generic.Queue[bool]]::new()
        function Confirm-SetupChoice { $answers.Dequeue() }
        function Get-BrowserArchiveTool { throw '7-Zip is missing' }
        function Start-Process { throw 'A prerequisite website was opened without consent.' }
        $answers.Enqueue($false)
        Assert-Equal (New-SetupPlan $config $browser) $null
        $answers.Enqueue($true)
        $answers.Enqueue($false)
        Assert-Equal (New-SetupPlan $config $browser) $null
        $answers.Enqueue($true)
        $answers.Enqueue($true)
        $answers.Enqueue($false)
        Assert-Equal (New-SetupPlan $config $browser) $null
        function Confirm-SetupArchiveTool { $true }
        foreach ($first in $false,$true) {
            foreach ($second in $false,$true) {
                foreach ($reply in $true,$true,$first,$second) { $answers.Enqueue($reply) }
                $plan = New-SetupPlan $config $browser
                Assert-Equal ($plan.Choices.Ubo.Status -ceq 'Pending') $first
                Assert-Equal ($plan.Choices.WebStoreHelper.Status -ceq 'Pending') $second
            }
        }
        Assert-Equal $answers.Count 0
    }

    Test-Case 'setup and extraction share the same 7-Zip binary policy and scoped validation' {
        $folder = Join-Path $lab 'archive-tool'
        [void][IO.Directory]::CreateDirectory($folder)
        $exe = Join-Path $folder '7z.exe'
        $dll = Join-Path $folder '7z.dll'
        $source = Join-Path $folder 'Binary.cs'
        $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
        function New-ArchiveBinary($Path, $Version, $Company = 'Igor Pavlov') {
            [IO.File]::WriteAllText($source, @"
using System.Reflection;
[assembly: AssemblyProduct("7-Zip")]
[assembly: AssemblyCompany("$Company")]
[assembly: AssemblyInformationalVersion("$Version")]
internal class Fixture { public static void Main() {} }
"@)
            & $compiler /nologo /target:winexe "/out:$Path" $source
            if ($LASTEXITCODE) { throw 'The archive tool fixture did not compile.' }
        }
        $checks = @{ Count = 0; Consent = 0; Accept = $false; Directory = $folder; Status = 'NotSigned'; Signer = 'Igor Pavlov' }
        function Get-BrowserArchiveDirectory { $checks.Directory }
        function Get-AuthenticodeSignature([string]$LiteralPath) {
            $checks.Count++
            if ($LiteralPath -ceq $exe) { return @{ Status = 'NotSigned' } }
            Assert-Equal $LiteralPath $dll
            $certificate = [pscustomobject]@{ Subject = $checks.Signer }
            $certificate | Add-Member -MemberType ScriptMethod -Name GetNameInfo -Value { $this.Subject }
            @{ Status = $checks.Status; SignerCertificate = $certificate }
        }
        function Confirm-SetupChoice { $checks.Consent++; $checks.Accept }
        New-ArchiveBinary $exe '26.06'
        Assert-Fails { Get-BrowserArchiveTool } '7z.dll is missing or unreadable'
        New-ArchiveBinary $dll '25.01'
        Assert-Fails { Get-BrowserArchiveTool } '7z.dll does not identify a supported'
        New-ArchiveBinary $dll '26.07'
        Assert-Fails { Get-BrowserArchiveTool } 'EXE and DLL versions differ'
        New-ArchiveBinary $dll '26.06' 'Other Vendor'
        Assert-Fails { Get-BrowserArchiveTool } '7z.dll does not identify a supported'
        New-ArchiveBinary $dll '26.06'
        $checks.Status = 'HashMismatch'
        Assert-Fails { Get-BrowserArchiveTool } '7z.dll does not have an accepted Authenticode'
        $checks.Status = 'Valid'
        $checks.Signer = 'Other Signer'
        Assert-Fails { Get-BrowserArchiveTool } '7z.dll does not have an accepted Authenticode'
        $checks.Signer = 'Igor Pavlov'
        $checks.Directory = Join-Path $lab 'archive-tool-link'
        New-Item -ItemType Junction -Path $checks.Directory -Target $folder | Out-Null
        try { Assert-Fails { Get-BrowserArchiveTool } 'without links or junctions' }
        finally { [IO.Directory]::Delete($checks.Directory) }
        $checks.Directory = $folder
        Assert-Equal (Confirm-SetupArchiveTool $true) $false
        $checks.Accept = $true
        $before = $checks.Count
        Invoke-WithBrowserArchiveTool {
            Assert-Equal (Confirm-SetupArchiveTool $true) $true
            Assert-Equal (Confirm-SetupArchiveTool $false) $true
            Assert-Equal (Get-BrowserArchiveTool).Path $exe
            Assert-Equal $checks.Count ($before + 2)
            $writeBlocked = $false
            try { [IO.File]::Open($dll, 'Open', 'Write', 'ReadWrite').Dispose() }
            catch { $writeBlocked = $true }
            Assert-Equal $writeBlocked $true
        }
        Assert-Equal $checks.Consent 2
        [IO.File]::Open($dll, 'Open', 'Write', 'ReadWrite').Dispose()
        $checks.Status = 'HashMismatch'
        Assert-Fails { Get-BrowserArchiveTool } 'https://www.7-zip.org/download.html'
    }

    Test-Case 'the original single-file launcher build exposes the actual version' {
        $folder = Join-Path $lab 'launcher-metadata'
        [void][IO.Directory]::CreateDirectory($folder)
        $src = Join-Path $PSScriptRoot '../src'
        Copy-Item -LiteralPath (Join-Path $src 'Launcher.cs') -Destination $folder
        Build-UpdaterLauncher $folder ([Environment]::ProcessPath)
        $version = (Get-UpdaterVersion (Join-Path $src 'Updater.version')).Text
        $info = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $folder 'ChromiumUpdater.exe'))
        Assert-Equal $info.ProductVersion $version
        Assert-Equal $info.FileVersion (($version -split '-')[0] + '.0')
    }

    Test-Case 'existing data targets the last used regular profile' {
        $data = Join-Path $lab 'profile-choice'
        foreach ($name in 'Default','Profile 2','Guest Profile') {
            [void][IO.Directory]::CreateDirectory((Join-Path $data $name))
            Write-Json (Join-Path $data "$name/Preferences") @{}
        }
        $config = @{ userData = $data }
        $state = Join-Path $data 'Local State'
        Write-Json $state @{ profile = @{ last_used = 'Profile 2' } }
        Assert-Equal (Get-SetupProfile $config) 'Profile 2'
        Write-Json $state @{ profile = @{ last_used = 'Guest Profile' } }
        Assert-Equal (Get-SetupProfile $config) 'Default'
        Assert-Equal (Test-OnboardingProfile $data 'Guest Profile') $false
    }

    Test-Case 'guided setup resumes saved choices and preserves existing or incomplete updater installations' {
        $root = New-PrivateRoot (Join-Path $lab 'setup-resume')
        $path = Join-Path $root 'config.json'
        $calls = @{ Choices = 0; Browser = 0; Shortcut = 0 }
        function Get-SetupConfig {
            $value = Read-Json (Join-Path $PSScriptRoot '../config.example.json')
            $value.architecture = 'arm64'
            $value
        }
        function Get-GuidedBrowser { @{ Kind = 'Fresh'; Architecture = 'arm64' } }
        function Test-BrowserBusy { $false }
        function Confirm-SetupArchiveTool { $true }
        function New-SetupPlan { $calls.Choices++; New-Plan }
        function Test-GuidedBrowserRecord { $false }
        function Install-GuidedBrowser { $calls.Browser++; if ($calls.Browser -eq 1) { throw 'interrupted before install' }; $true }
        function Install-LauncherFiles {
            [void][IO.Directory]::CreateDirectory((Join-Path $root 'app'))
            [IO.File]::WriteAllText((Join-Path $root 'app/ChromiumUpdater.exe'), 'launcher')
        }
        function Set-UpdaterShortcut { $calls.Shortcut++ }
        function Read-Host { '' }
        Assert-Fails { Invoke-GuidedSetup $root } 'interrupted before install'
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Pending'
        $hash = (Get-FileHash -LiteralPath $path).Hash
        Invoke-GuidedSetup $root
        Invoke-GuidedSetup $root
        Assert-Equal $calls.Choices 1
        Assert-Equal $calls.Browser 2
        Assert-Equal $calls.Shortcut 2
        Assert-Equal (Read-Onboarding $root).Phase 'Ready'
        Assert-Equal (Get-FileHash -LiteralPath $path).Hash $hash
        Assert-Equal (Read-Json $path).architecture 'arm64'

        $existing = New-PrivateRoot (Join-Path $lab 'existing-updater')
        $config = Join-Path $existing 'config.json'
        Write-Json $config @{ preserve = 'settings from an existing install' }
        Assert-Fails { Invoke-GuidedSetup $existing } 'incomplete updater installation'
        [void][IO.Directory]::CreateDirectory((Join-Path $existing 'app'))
        [IO.File]::WriteAllText((Join-Path $existing 'app/ChromiumUpdater.exe'), 'launcher')
        [IO.File]::WriteAllText((Join-Path $existing 'app/Worker.ps1'), 'worker')
        Invoke-GuidedSetup $existing
        Assert-Equal (Read-Json $config).preserve 'settings from an existing install'
        Assert-Equal (Read-Onboarding $existing) $null
        Assert-Equal $calls.Choices 1
        Write-Json (Join-Path $existing 'installation.json') @{ Previous = 'fixture' }
        Assert-Fails { Invoke-GuidedSetup $existing } 'browser installation was interrupted'
    }

    Test-Case 'guided uninstall confirms removal and preserves browser, settings, backups and shortcut ownership' {
        $root = New-PrivateRoot (Join-Path $lab 'guided-uninstall')
        $app = Join-Path $root 'app'
        $browser = Join-Path $root 'fixture/chrome.exe'
        $profile = Join-Path $root 'fixture-profile'
        foreach ($folder in $app,([IO.Path]::GetDirectoryName($browser)),$profile,(Join-Path $root 'backups')) {
            [void][IO.Directory]::CreateDirectory($folder)
        }
        $config = Read-Json (Join-Path $PSScriptRoot '../config.example.json')
        $config.browserPath = $browser
        $config.userData = $profile
        Write-Json (Join-Path $root 'config.json') $config
        $exe = Join-Path $app 'ChromiumUpdater.exe'
        foreach ($path in $exe,$browser,(Join-Path $app 'Worker.ps1'),(Join-Path $profile 'Preferences'),
            (Join-Path $root 'backups/recovery.txt')) { [IO.File]::WriteAllText($path, 'fixture') }
        [IO.File]::WriteAllText((Join-Path $app 'Updater.version'), '0.1.1-rc.3')
        Write-Json (Join-Path $root 'installation.json') @{ Recovery = 'preserved' }
        $markerHash = (Get-FileHash -LiteralPath (Join-Path $root 'installation.json')).Hash
        Set-UpdaterShortcut $root -Require
        $link = Join-Path $root 'test-programs/Chromium Updater.lnk'
        $links = @{ Desktop = Join-Path $root 'Chromium.lnk'; StartMenu = Join-Path $root 'Unowned Chromium.lnk' }
        function Get-ChromiumShortcutPaths { $links }
        $shell = New-Object -ComObject WScript.Shell
        $managed = $shell.CreateShortcut($links.Desktop)
        $managed.TargetPath = $browser
        $managed.Save()
        $original = (Get-FileHash -LiteralPath $links.Desktop).Hash
        Set-LauncherShortcuts $root $false
        $managedBytes = [IO.File]::ReadAllBytes($links.Desktop)
        $unowned = $shell.CreateShortcut($links.StartMenu)
        $unowned.TargetPath = $browser
        $unowned.Save()
        $unownedHash = (Get-FileHash -LiteralPath $links.StartMenu).Hash
        $managed = $shell.CreateShortcut($links.Desktop)
        $managed.Arguments = '--edited'
        $managed.Save()
        $edited = (Get-FileHash -LiteralPath $links.Desktop).Hash
        Assert-Fails { Set-LauncherShortcuts $root $true } 'shortcut was changed'
        Assert-Equal (Get-FileHash -LiteralPath $links.Desktop).Hash $edited
        [IO.File]::WriteAllBytes($links.Desktop, $managedBytes)
        Set-LauncherShortcuts $root $true
        Assert-Equal (Get-FileHash -LiteralPath $links.Desktop).Hash $original
        Assert-Equal (Get-FileHash -LiteralPath $links.StartMenu).Hash $unownedHash

        $answers = [Collections.Generic.Queue[string]]::new()
        function Read-Host { $answers.Dequeue() }
        foreach ($reply in 'U','') { $answers.Enqueue($reply) }
        Invoke-GuidedSetup $root
        Assert-Equal ([IO.File]::Exists($exe)) $true
        Assert-Equal ([IO.File]::Exists($link)) $true
        $receipt = Join-Path $root 'updater-uninstalled.json'
        Assert-Equal ([IO.File]::Exists($receipt)) $false
        foreach ($reply in 'U','y','') { $answers.Enqueue($reply) }
        Invoke-GuidedSetup $root
        Assert-Equal ([IO.Directory]::Exists($app)) $false
        Assert-Equal ([IO.File]::Exists($link)) $false
        Assert-Equal $answers.Count 0
        Assert-Equal (Read-Json $receipt).Status 'Removed'
        Assert-Fails { Invoke-GuidedSetup $root } 'browser installation was interrupted'
        Assert-Equal (Get-FileHash -LiteralPath (Join-Path $root 'installation.json')).Hash $markerHash
        Assert-Equal (Read-Json $receipt).Status 'Removed'
        foreach ($path in 'config.json','installation.json','fixture/chrome.exe','fixture-profile/Preferences',
            'backups/recovery.txt','shortcut-backups/Desktop.lnk') {
            Assert-Equal ([IO.File]::Exists((Join-Path $root $path))) $true
        }
    }

    Test-Case 'guided reinstall reuses saved setup and older settings after a completed uninstall' {
        $Guided = $true
        foreach ($hasPlan in $true,$false) {
            $root = New-PrivateRoot (Join-Path $lab "reinstall-$hasPlan")
            $app = Join-Path $root 'app'
            $configPath = Join-Path $root 'config.json'
            $receipt = Join-Path $root 'updater-uninstalled.json'
            $planPath = Join-Path $root 'onboarding.json'
            $exe = Join-Path $app 'ChromiumUpdater.exe'
            $config = Read-Json (Join-Path $PSScriptRoot '../config.example.json')
            $config.browserPath = Join-Path $root 'fixture/chrome.exe'
            $config.userData = Join-Path $root 'fixture-profile'
            $config.browserArgs = @('--new-window')
            $config.selfUpdateEnabled = $false
            if ($hasPlan) {
                $plan = New-Plan Ready
                $plan.Profile = 'Profile 2'
                $plan.Choices.Ubo.ClosedReason = 'Canceled'
                Save-Onboarding $root $plan
            } else {
                $config.installOnLaunch = $true
                [void]$config.Remove('browserUpdateMode')
                [void]$config.Remove('browserTrust')
            }
            Write-Json $configPath $config
            foreach ($folder in $app,([IO.Path]::GetDirectoryName($config.browserPath)),$config.userData,(Join-Path $root 'backups')) {
                [void][IO.Directory]::CreateDirectory($folder)
            }
            $protected = @($configPath,$config.browserPath,(Join-Path $config.userData 'Preferences'),
                (Join-Path $root 'backups/evidence.txt'),(Join-Path $root 'installation-recovered-fixture.json'))
            foreach ($path in $protected | Select-Object -Skip 1) { [IO.File]::WriteAllText($path, 'fixture') }
            if ($hasPlan) { $protected += $planPath }
            $before = (Get-FileHash -LiteralPath $protected).Hash -join ','
            [IO.File]::WriteAllText($exe, 'fixture')
            [IO.File]::WriteAllText((Join-Path $app 'Worker.ps1'), 'fixture')
            [IO.File]::WriteAllText((Join-Path $app 'Updater.version'), '0.1.1-rc.3')
            Set-UpdaterShortcut $root -Require
            $link = Join-Path $root 'test-programs/Chromium Updater.lnk'
            $answers = [Collections.Generic.Queue[string]]::new()
            function Read-Host { $answers.Dequeue() }
            function Get-GuidedBrowser { throw 'Reinstall must not inspect or enroll the browser.' }
            function Confirm-SetupArchiveTool { throw 'Reinstall must not inspect a Chromium installer.' }
            foreach ($reply in 'U','y','') { $answers.Enqueue($reply) }
            Invoke-GuidedSetup $root
            $receiptHash = (Get-FileHash -LiteralPath $receipt).Hash
            Assert-Equal (Read-Json $receipt).Version '0.1.1-rc.3'
            $answers.Enqueue('')
            Invoke-GuidedSetup $root
            Assert-Equal ([IO.Directory]::Exists($app)) $false
            Assert-Equal (Get-FileHash -LiteralPath $receipt).Hash $receiptHash
            if ($hasPlan) {
                [IO.File]::WriteAllText($link, 'unowned fixture link')
                $answers.Enqueue('y')
                Assert-Fails { Invoke-GuidedSetup $root } 'shortcut already exists'
                Assert-Equal ([IO.Directory]::Exists($app)) $false
                Assert-Equal ([IO.File]::ReadAllText($link)) 'unowned fixture link'
                Assert-Equal (Get-FileHash -LiteralPath $receipt).Hash $receiptHash
                [IO.File]::Delete($link)
            }
            $answers.Enqueue('y')
            Invoke-GuidedSetup $root
            $sourceVersion = (Get-UpdaterVersion (Join-Path $setupSource 'Updater.version')).Text
            Assert-Equal (Get-UpdaterVersion (Join-Path $app 'Updater.version')).Text $sourceVersion
            Assert-Equal ([IO.File]::Exists($exe)) $true
            Assert-Equal ([IO.File]::Exists($link)) $true
            Assert-Equal ([IO.File]::Exists($receipt)) $false
            Assert-Equal ([IO.File]::Exists((Join-Path $root 'config.legacy.json'))) $false
            Assert-Equal ([IO.File]::Exists($planPath)) $hasPlan
            Assert-Equal ((Get-FileHash -LiteralPath $protected).Hash -join ',') $before
            Assert-Equal $answers.Count 0
        }
    }

    Test-Case 'guided reinstall refuses interrupted, ambiguous or older-source installations' {
        $root = New-PrivateRoot (Join-Path $lab 'interrupted-maintenance')
        $app = Join-Path $root 'app'
        $receipt = Join-Path $root 'updater-uninstalled.json'
        $config = Read-Json (Join-Path $PSScriptRoot '../config.example.json')
        $config.browserPath = Join-Path $root 'fixture/chrome.exe'
        $config.userData = Join-Path $root 'fixture-profile'
        Write-Json (Join-Path $root 'config.json') $config
        Save-Onboarding $root (New-Plan Ready)
        function Read-Host { throw 'An ambiguous installation must not offer a guided action.' }
        Assert-Fails { Invoke-GuidedSetup $root } 'incomplete updater installation'

        [void][IO.Directory]::CreateDirectory($app)
        [IO.File]::WriteAllText((Join-Path $app 'ChromiumUpdater.exe'), 'fixture')
        [IO.File]::WriteAllText((Join-Path $app 'Worker.ps1'), 'fixture')
        [IO.File]::WriteAllText((Join-Path $app 'Updater.version'), '0.1.1-rc.3')
        $slot = Join-Path $root 'updater-b'
        [void][IO.Directory]::CreateDirectory($slot)
        $junction = Join-Path $slot 'unexpected-link'
        New-Item -ItemType Junction -Path $junction -Target $lab | Out-Null
        try { Assert-Fails { Remove-UpdaterInstallation $root -RequireReceipt } 'link or junction' }
        finally { [IO.Directory]::Delete($junction) }
        Assert-Equal ([IO.Directory]::Exists($app)) $false
        Assert-Equal (Read-Json $receipt).Status 'Removing'
        Assert-Fails { Invoke-GuidedSetup $root } 'could not confirm a completed uninstall'
        Assert-Equal ([IO.Directory]::Exists($slot)) $true
        [IO.Directory]::Delete($slot)
        Assert-Fails { Invoke-GuidedSetup $root } 'could not confirm a completed uninstall'

        Write-Json $receipt @{ Schema = 1; Status = 'Removed'; Version = '0.1.1-rc.3' }
        $staged = Join-Path $root ('app-staged-' + ('a' * 32))
        [void][IO.Directory]::CreateDirectory($staged)
        Assert-Fails { Invoke-GuidedSetup $root } 'setup files remain'
        Assert-Equal ([IO.Directory]::Exists($staged)) $true
        [IO.Directory]::Delete($staged)
        [void][IO.Directory]::CreateDirectory($app)
        Assert-Fails { Invoke-GuidedSetup $root } 'Updater files remain'
        Assert-Equal ([IO.Directory]::Exists($app)) $true
        [IO.Directory]::Delete($app)
        $configPath = Join-Path $root 'config.json'
        [IO.File]::Delete($configPath)
        Assert-Fails { Invoke-GuidedSetup $root } 'saved updater configuration is missing'
        Assert-Equal ([IO.File]::Exists($configPath)) $false
        Write-Json $configPath $config
        $future = '99999999999.0.0'
        Write-Json $receipt @{ Schema = 1; Status = 'Removed'; Version = $future }
        Assert-Fails { Invoke-GuidedSetup $root } "$future or newer"
        Assert-Equal (Read-Json $receipt).Version $future
        Assert-Equal ([IO.Directory]::Exists($app)) $false
    }

    Test-Case 'fresh browser trust and exact MV2 failure require explicit decisions before install' {
        $root = New-PrivateRoot (Join-Path $lab 'gate')
        $plan = New-Plan
        $plan.Choices.Ubo.Status = 'Pending'
        $config = @{ architecture = 'arm64'; browserTrust = @{ allowUnsigned = $false; signerSha256 = $null } }
        $fixture = @{ Run = 0; Consent = $false; Installs = 0 }
        function Test-BrowserBusy { $false }
        function Get-SetupBrowserCandidates { @{ Tag = '158.0.8127.88-1.1' } }
        function Get-BrowserArtifact { @{ Signer = $null } }
        function Confirm-SetupChoice { $fixture.Consent }
        function Get-BrowserCompatibility($Root, $Candidate, $Artifact, $NeedsMv2, [switch]$IncludeSetup) {
            Assert-Equal ([bool]$IncludeSetup) $true
            if ($NeedsMv2) { $fixture.Run++; return @{ Status = 'Incompatible'; Detail = 'fixture' } }
            @{ Status = 'Pass'; Files = @{ 'chrome.exe' = 'fixture' } }
        }
        function Install-BrowserCandidate($Root, $Config, $Installed, $Candidate, $Artifact, $Payload, $Compatibility, [switch]$Fresh) {
            Assert-Equal ([bool]$Fresh) $true
            Assert-Equal $Installed $null
            Assert-Equal $Compatibility $null
            Assert-Equal $Payload['chrome.exe'] 'fixture'
            $fixture.Installs++
            'Installed'
        }
        $browser = @{ Kind = 'Fresh' }
        Assert-Fails { Install-GuidedBrowser $root $config $plan $browser } 'does not accept this unsigned installer'
        $config.browserTrust.allowUnsigned = $true
        Assert-Equal (Install-GuidedBrowser $root $config $plan $browser) $false
        Assert-Equal $fixture.Run 1
        Assert-Equal $fixture.Installs 0
        $fixture.Consent = $true
        Assert-Equal (Install-GuidedBrowser $root $config $plan $browser) $true
        Assert-Equal $fixture.Installs 1
        Assert-Equal (Read-Onboarding $root).Choices.Ubo.Status 'Declined'
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Pending'
    }

    Test-Case 'guided enrollment shares extraction and rechecks the installed setup executable after the MV2 test' {
        $root = New-PrivateRoot (Join-Path $lab 'enrollment')
        $application = Join-Path $root 'browser'
        $version = [version]'158.0.8127.88'
        $setup = "$version\Installer\setup.exe"
        $expected = @{}
        foreach ($relative in 'chrome.exe','chrome_proxy.exe',"$version\chrome.dll",$setup) {
            $path = Join-Path $application $relative
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            [IO.File]::WriteAllText($path, $relative)
            $expected[$relative] = (Get-FileHash -LiteralPath $path).Hash
        }
        $config = @{ browserPath = Join-Path $application 'chrome.exe'; architecture = 'x64'
            browserTrust = @{ allowUnsigned = $true; signerSha256 = $null } }
        $plan = New-Plan
        $plan.Architecture = 'x64'
        $plan.Browser = 'Existing'
        $plan.BrowserVersion = "$version"
        $plan.Choices.Ubo.Status = 'Pending'
        $browser = @{ Kind = 'Existing' }
        $matching = @{ Tag = "$version-2"; Version = $version; Architecture = 'x64'; Digest = 'a' * 64; Size = 42 }
        $different = $matching.Clone()
        $different.Tag = "$version-1"
        $different.Digest = 'b' * 64
        $fixture = @{ Extracts = 0; Runs = 0; Status = 'Incompatible'; ChangeSetup = $false }
        function Test-BrowserBusy { $false }
        function Assert-RegisteredInstall { }
        function Get-SetupBrowserCandidates { $different; $matching }
        function Get-BrowserArtifact($Root, $Candidate) { @{ Path = $Candidate.Tag; Signer = $null } }
        function Expand-BrowserPayload($Lab, $Candidate, $Artifact, [switch]$IncludeSetup) {
            Assert-Equal $Artifact.Path $Candidate.Tag
            Assert-Equal ([bool]$IncludeSetup) $true
            $fixture.Extracts++
            $files = $expected.Clone()
            if ($Candidate.Tag -ceq $different.Tag) { $files[$setup] = '0' * 64 }
            @{ Exe = Join-Path $Lab 'chrome.exe'; Files = $files }
        }
        function Get-ExtensionRelease { @{ Version = '1.77.4'; Size = 5; Digest = 'c' * 64 } }
        function Get-VerifiedExtensionPackage { @{ Manifest = @{ manifest_version = 2; update_url = $script:UboUrl } } }
        function Invoke-Mv2Fixture($Lab, $Exe) {
            Assert-Equal $Exe (Join-Path $Lab 'chrome.exe')
            $fixture.Runs++
            if ($fixture.ChangeSetup) { [IO.File]::WriteAllText((Join-Path $application $setup), 'changed') }
            @{ Status = $fixture.Status; Detail = 'fixture' }
        }
        function Confirm-SetupChoice { $true }
        Assert-Equal (Install-GuidedBrowser $root $config $plan $browser) $true
        Assert-Equal $fixture.Extracts 2
        Assert-Equal $fixture.Runs 1
        Assert-Equal $plan.Choices.Ubo.Status 'Declined'
        Assert-Equal (Read-Json (Join-Path $root 'browser-release.json')).Tag $matching.Tag
        Assert-Equal ([IO.Directory]::Exists((Join-Path $root 'mv2-work'))) $false
        $plan.Choices.Ubo.Status = 'Pending'
        $fixture.Status = 'Pass'
        $fixture.ChangeSetup = $true
        Assert-Fails { Install-GuidedBrowser $root $config $plan $browser } 'changed during verification'
        Assert-Equal $fixture.Extracts 4
        Assert-Equal $fixture.Runs 2
        Assert-Equal (Read-Json (Join-Path $root 'browser-release.json'))['Mv2'] $null
        Assert-Equal ([IO.Directory]::Exists((Join-Path $root 'mv2-work'))) $false
    }

    Test-Case 'fresh install verifies the payload, skips backup, and preserves evidence on interruption' {
        $root = New-PrivateRoot (Join-Path $lab 'fresh-installer')
        $app = Join-Path $root 'fixture-app'
        $version = [version]'158.0.8127.88'
        $config = @{ browserPath = Join-Path $app 'chrome.exe'; architecture = 'x64'
            browserTrust = @{ allowUnsigned = $true; signerSha256 = $null } }
        $source = Join-Path $root 'Fixture.cs'
        $exe = Join-Path $root 'fixture-installer.exe'
        [IO.File]::WriteAllText($source, @'
using System.IO;
public static class InstallerFixture {
    public static int Main(string[] args) {
        if (args[0] != "--do-not-launch-chrome") return 7;
        string root = Path.GetDirectoryName(args[1].Substring("--installerdata=".Length));
        if (!File.ReadAllText(Path.Combine(root, "installation.json")).Contains("\"Fresh\": true")) return 8;
        var app = Path.Combine(root, "fixture-app");
        Directory.CreateDirectory(Path.Combine(app, "158.0.8127.88"));
        File.WriteAllText(Path.Combine(app, "chrome.exe"), "browser");
        File.WriteAllText(Path.Combine(app, "chrome_proxy.exe"), "proxy");
        File.WriteAllText(Path.Combine(app, "158.0.8127.88", "chrome.dll"), "payload");
        return 0;
    }
}
'@)
        $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
        & $compiler /nologo /target:winexe "/out:$exe" $source
        if ($LASTEXITCODE) { throw 'The fresh installer fixture did not compile.' }
        $candidate = @{ Version = $version; Tag = "$version-1.1"; Architecture = 'x64'; Revision = [version]'1.1'
            Name = [IO.Path]::GetFileName($exe); Digest = (Get-FileHash -LiteralPath $exe).Hash; Size = (Get-Item -LiteralPath $exe).Length }
        $artifact = @{ Path = $exe; Signer = $null }
        $bad = @{ "$version\chrome.dll" = '0' * 64 }
        $good = @{ "$version\chrome.dll" = [Convert]::ToHexString(
            [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes('payload'))) }
        function Test-BrowserBusy { $false }
        function Get-CimInstance { }
        function Assert-FreshBrowserTarget {
            if (Test-Path -LiteralPath $app) { throw 'Existing fixture files found' }
        }
        function Get-BrowserVersion {
            if (![IO.File]::Exists($config.browserPath)) { throw 'Fixture browser is absent.' }
            $version
        }
        function Assert-RegisteredInstall { [void](Get-BrowserVersion) }
        function New-BrowserBackup { throw 'A fresh install tried to back up a nonexistent browser.' }
        $pending = Join-Path $root 'installation.json'
        Assert-Fails { Install-BrowserCandidate $root $config $null $candidate $artifact $bad -Fresh } 'do not match the verified installer payload'
        $marker = Read-Json $pending
        Assert-Equal $marker.Fresh $true
        Assert-Equal $marker['Backup'] $null
        Assert-Equal ([IO.File]::Exists((Join-Path $root 'browser-release.json'))) $false
        Assert-Fails { Install-BrowserCandidate $root $config $null $candidate $artifact $good -Fresh } 'interrupted installation'
        $plan = New-Plan
        $plan.Architecture = 'x64'
        $recovery = @{ Matches = $false }
        function Get-GuidedBrowser { @{ Kind = 'Existing'; Architecture = 'x64'; Version = $version } }
        function Get-StableRelease { @{} }
        function Get-WindowsCandidate { $candidate }
        function Get-BrowserArtifact { $artifact }
        function Confirm-SetupArchiveTool { $true }
        function Get-BrowserCompatibility {
            @{ Status = 'Pass'; Files = $(if ($recovery.Matches) { $good } else { $bad }) }
        }
        Assert-Fails { Complete-InterruptedFreshInstall $root $config $plan $pending } 'does not match the verified payload'
        Assert-Equal ([IO.File]::Exists($pending)) $true
        $recovery.Matches = $true
        Assert-Equal (Complete-InterruptedFreshInstall $root $config $plan $pending) $true
        Assert-Equal ([IO.File]::Exists($pending)) $false
        Assert-Equal @(Get-ChildItem -LiteralPath $root -Filter 'installation-recovered-*.json').Count 1
        $verified = Read-Json (Join-Path $root 'browser-release.json')
        Assert-Equal $verified.Tag $candidate.Tag
        Assert-Equal $verified.Identity (Get-InstalledBrowserIdentity $config $version $good)
    }

    Test-Case 'selected first-run CRX waits for MIME prompt, retries only explicitly, and reconciles verified ID and version' {
        $root = New-PrivateRoot (Join-Path $lab 'extensions')
        $data = Join-Path $root 'data'
        [void][IO.Directory]::CreateDirectory((Join-Path $data 'Default'))
        Write-Json (Join-Path $data 'Default/Preferences') @{}
        $config = @{ userData = $data; browserArgs = @(); browserPath = Join-Path $root 'chrome.exe'; extensions = @{} }
        $plan = New-Plan Ready
        Save-Onboarding $root $plan
        $version = [version]'158.0.8127.88'
        $manifest = @{ name = 'Chromium Web Store'; version = '1.5.5.4'; manifest_version = 2; update_url = $script:WebStoreUrl }
        $bytes = [byte[]](1, 2, 3)
        $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        $asset = @{ Version = $manifest.version; Digest = $digest; Size = $bytes.Length }
        $fixture = @{ Mime = $false; Launches = 0; Existing = $null; Requests = 0; PackageChecks = 0; FailStart = $false }
        function Get-ExtensionRelease($Channel, $ExactVersion) {
            Assert-Equal $Channel 'WebStoreHelper'
            if ($ExactVersion) { Assert-Equal $ExactVersion $asset.Version }
            $fixture.Requests++
            $asset
        }
        function Get-VerifiedExtensionPackage {
            $fixture.PackageChecks++
            @{ Manifest = $manifest; Bytes = $bytes }
        }
        function Get-ChromiumHandoffScope { @{ Data = $data; Switches = @{} } }
        function Find-ReadyChromium { 42 }
        function Get-RunningChromiumSwitches { @{} }
        function Test-ChromiumExtensionPrompt { $fixture.Mime }
        function Get-ExtensionInventory { if ($fixture.Existing) { $fixture.Existing } }
        function Assert-ExtensionKey($Id) { Assert-Equal $Id $script:WebStoreId }
        function Start-Chromium($Config, $Arguments) {
            if ($fixture.FailStart) { throw 'creation failed' }
            Assert-Equal $Arguments[1] '--profile-directory=Default'
            $fixture.Launches++
        }
        $staged = Get-OnboardingChecks $root $config $version (Read-Onboarding $root) @() @{} $true
        $state = @{ Inventory = @{}; OnboardingRequests = $staged.Records }
        $statePath = Join-Path $root 'state.json'
        $key = "Default/$script:WebStoreId"
        Assert-Equal $staged.Candidates.Count 1
        Assert-Equal (Invoke-ExtensionHandoffs $config @() $staged.Candidates $state $statePath $false) $false
        Assert-Equal $state.OnboardingRequests[$key].AwaitingPromptDigest $digest
        Assert-Equal (Test-AwaitingExtensionHandoff $config @() $state.Inventory $state.OnboardingRequests) $false
        $fixture.Mime = $true
        Assert-Equal (Test-AwaitingExtensionHandoff $config @() $state.Inventory $state.OnboardingRequests) $true
        $fixture.FailStart = $true
        Assert-Equal (Invoke-ExtensionHandoffs $config @() $staged.Candidates $state $statePath $false) $false
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Submitted $false
        $fixture.FailStart = $false
        Assert-Equal (Invoke-ExtensionHandoffs $config @() $staged.Candidates $state $statePath $false) $true
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Pending'
        $staged = Get-OnboardingChecks $root $config $version (Read-Onboarding $root) @() @{} $true
        $state.OnboardingRequests = $staged.Records
        Assert-Equal (Invoke-ExtensionHandoffs $config @() $staged.Candidates $state $statePath $false) $true
        Assert-Equal $fixture.Launches 1
        Assert-Equal (Invoke-ExtensionHandoffs $config @() $staged.Candidates $state $statePath $true) $true
        Assert-Equal $fixture.Launches 2
        $fixture.Existing = [pscustomobject]@{
            Profile = 'Default'; Id = $script:WebStoreId; Manifest = $manifest.Clone(); Location = 1; Enabled = $false
        }
        $fixture.Existing.Manifest.version = '1.5.5.3'
        Assert-Equal (Get-OnboardingChecks $root $config $version (Read-Onboarding $root) @($fixture.Existing) @{} $true).Status 'Action'
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Pending'
        $fixture.Existing.Manifest.version = $asset.Version
        $check = New-ExtensionCheck $root
        $requests = $fixture.Requests
        $packageChecks = $fixture.PackageChecks
        $registered = @($fixture.Existing)
        Assert-Equal (Invoke-ExtensionChecks $registered $config $version @{} $true $root $null $false $check).Status 'Complete'
        Assert-Equal (Get-OnboardingChecks $root $config $version (Read-Onboarding $root) $registered @{} $true $false $null $check).Status 'Complete'
        Assert-Equal $fixture.Requests ($requests + 1)
        Assert-Equal $fixture.PackageChecks ($packageChecks + 1)
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Installed'
        Assert-Equal $fixture.Existing.Enabled $false
        $requests = $fixture.Requests
        Assert-Equal (Get-OnboardingChecks $root $config $version (Read-Onboarding $root) @() @{} $true).Candidates.Count 0
        Assert-Equal $fixture.Requests $requests
    }

    Test-Case 'an explicit retry after a browser update needs a new exact uBlock Origin compatibility pass' {
        $root = New-PrivateRoot (Join-Path $lab 'updated-browser')
        $plan = New-Plan Ready
        $plan.Choices.WebStoreHelper.Status = 'Declined'
        $plan.Choices.Ubo = @{ Status = 'Pending'; Version = '1.77.2'; Digest = 'a' * 64; Submitted = $true }
        Save-Onboarding $root $plan
        $installed = [version]'158.0.8127.88'
        $config = @{ extensions = @{} }
        $bytes = [byte[]](4, 5, 6)
        $asset = @{ Version = '1.77.4'; Digest = [Convert]::ToHexString(
            [Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant(); Size = $bytes.Length }
        $test = @{ Runs = 0; Pass = $false }
        function Get-InstalledMv2Evidence { }
        function Update-OnboardingUboEvidence {
            $test.Runs++
            if (!$test.Pass) { throw 'Incompatible fixture' }
            @{ UboVersion = $asset.Version; UboDigest = $asset.Digest }
        }
        function Get-ExtensionRelease($Channel, $ExactVersion) {
            Assert-Equal $Channel 'Ubo'
            Assert-Equal $ExactVersion $asset.Version
            $asset
        }
        function Get-ChannelPackage { @{ Manifest = @{}; Bytes = $bytes } }
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @() @{} $true $false).Candidates.Count 0
        Assert-Equal $test.Runs 0
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @() @{} $true $true).Candidates.Count 0
        Assert-Equal (Read-Onboarding $root).Choices.Ubo.Version '1.77.2'
        $test.Pass = $true
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @() @{} $true $true).Candidates.Count 1
        Assert-Equal $test.Runs 2
        Assert-Equal (Read-Onboarding $root).Choices.Ubo.Version '1.77.4'
        Assert-Equal (Read-Onboarding $root).Choices.Ubo.Status 'Pending'
    }

    Test-Case 'Shift cancels either recommendation independently and pending requests never count as removals' {
        $root = New-PrivateRoot (Join-Path $lab 'cancel-onboarding')
        $plan = New-Plan Ready
        $plan.Choices.Ubo = @{ Status = 'Pending'; Version = '1.77.4'; Digest = 'a' * 64; Submitted = $true }
        Save-Onboarding $root $plan
        $ubo = "Default/$script:UboId"
        $helper = "Default/$script:WebStoreId"
        $normal = 'Default/' + ('d' * 32)
        $component = 'Default/' + ('e' * 32)
        $now = [DateTimeOffset]::Now
        $state = @{ Schema = 1; Status = 'Complete'; Day = $now.ToString('yyyy-MM-dd'); Attempt = $now.ToString('o')
            Inventory = @{
                $ubo = @{ Update = 'Pending'; HandoffDigest = 'a' * 64 }
                $helper = @{ Update = 'Pending'; AwaitingPromptDigest = 'b' * 64 }
                $normal = @{ Update = 'Pending'; Location = 1; Enabled = $false }
                $component = @{ Update = 'Component'; Location = 5 }
            }
        }
        Write-Json (Join-Path $root 'state.json') $state
        $inputChoice = @{ Key = '1' }
        function Read-Host { $inputChoice.Key }
        function Read-Config { @{ extensions = @{} } }
        function Get-ExtensionRelease { throw 'Canceled recommendations must never query releases.' }
        $NoLaunch = $true
        Assert-Equal (Read-ExtensionAction $state $plan) 'Ubo'
        Assert-Equal (Invoke-UpdateSession $root 'Ubo') 0
        $plan = Read-Onboarding $root
        Assert-Equal $plan.Choices.Ubo.Status 'Declined'
        Assert-Equal $plan.Choices.Ubo.ClosedReason 'Canceled'
        Assert-Equal $plan.Choices.Ubo.Submitted $true
        Assert-Equal $plan.Choices.WebStoreHelper.Status 'Pending'
        $state = Read-DailyState (Join-Path $root 'state.json')
        $requests = Get-OnboardingRequests $plan $state
        Assert-Equal $requests.Count 1
        Assert-Equal $requests[$helper].AwaitingPromptDigest ('b' * 64)
        Assert-Equal $state.Inventory.Count 2
        $messages = [Collections.Generic.List[string]]::new()
        function Write-Status($Level, $Message) { $messages.Add($Message) }
        [void](Invoke-ExtensionChecks @() @{ extensions = @{} } ([version]'158.0.8127.88') $state.Inventory $false '' $null $false)
        Assert-Equal @($messages | Where-Object { $_.Contains('no longer registered') }).Count 2
        Assert-Equal @($messages | Where-Object { $_.Contains('browser-managed component') }).Count 1
        Assert-Equal @($messages | Where-Object { $_.Contains($script:UboId) -or $_.Contains($script:WebStoreId) }).Count 0
        Assert-Equal (Read-ExtensionAction $state $plan) $null
        $inputChoice.Key = '2'
        Assert-Equal (Read-ExtensionAction $state $plan) 'WebStoreHelper'
        Assert-Equal (Invoke-UpdateSession $root 'WebStoreHelper') 0
        $plan = Read-Onboarding $root
        Assert-Equal $plan.Choices.WebStoreHelper.Status 'Declined'
        Assert-Equal $plan.Choices.WebStoreHelper.ClosedReason 'Canceled'
        Assert-Equal (Get-OnboardingRequests $plan $state).Count 0
        Assert-Equal (Get-OnboardingChecks $root @{ extensions = @{} } ([version]'158.0.8127.88') $plan @() @{} $true $true).Candidates.Count 0
    }

    Test-Case 'reconciliation accepts an exact trusted installed version and keeps mismatches available for review' {
        $root = New-PrivateRoot (Join-Path $lab 'changed-version')
        $plan = New-Plan Ready
        $plan.Choices.WebStoreHelper = @{ Status = 'Pending'; Version = '1.5.5.4'; Digest = 'a' * 64; Submitted = $true }
        $signedManifest = @{ name = 'Chromium Web Store'; version = '1.5.5.3'; manifest_version = 2; update_url = $script:WebStoreUrl }
        $extension = [pscustomobject]@{ Profile = 'Default'; Id = $script:WebStoreId; Manifest = $signedManifest.Clone(); Location = 1; Enabled = $false }
        $installed = [version]'158.0.8127.88'
        $config = @{ extensions = @{} }
        $fixture = @{ Package = $false; Releases = 0 }
        function Get-ExtensionRelease($Channel, $ExactVersion) {
            Assert-Equal $Channel 'WebStoreHelper'
            Assert-Equal $ExactVersion $signedManifest.version
            $fixture.Releases++
            @{ Version = $signedManifest.version; Digest = 'b' * 64; Size = 50 }
        }
        function Assert-ExtensionKey($Id) { Assert-Equal $Id $script:WebStoreId }
        function Get-VerifiedExtensionPackage {
            if (!$fixture.Package) { throw 'CRX verification failed.' }
            @{ Manifest = $signedManifest }
        }
        Save-Onboarding $root $plan
        $extension.Location = 4
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @($extension) @{} $true).NeedsReview $true
        Assert-Equal $fixture.Releases 0
        $extension.Location = 1
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @($extension) @{} $true).NeedsReview $true
        $fixture.Package = $true
        $extension.Manifest.permissions = @('tabs')
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @($extension) @{} $true).NeedsReview $true
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Pending'
        [void]$extension.Manifest.Remove('permissions')
        $verified = Get-OnboardingChecks $root $config $installed $plan @($extension) @{} $true
        Assert-Equal $verified.Status 'Complete'
        Assert-Equal $verified.Candidates.Count 0
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Installed'
        Assert-Equal $extension.Enabled $false

        $plan.Choices.WebStoreHelper = @{ Status = 'Pending' }
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @($extension) @{} $true).Status 'Complete'
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.Status 'Installed'
        $plan.Choices.WebStoreHelper = @{ Status = 'Pending'; Seen = $true }
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @() @{} $true).Candidates.Count 0
        Assert-Equal (Read-Onboarding $root).Choices.WebStoreHelper.ClosedReason 'Removed'
        $plan.Choices.Ubo.Status = 'Pending'
        $legacy = [pscustomobject]@{ Profile = 'Default'; Id = $script:OldUboId; Enabled = $false }
        Assert-Equal (Get-OnboardingChecks $root $config $installed $plan @($legacy) @{} $true).Candidates.Count 0
        Assert-Equal (Read-Onboarding $root).Choices.Ubo.Status 'Existing'
        Assert-Equal $legacy.Enabled $false
    }
} finally {
    Assert-PrivateRoot $lab
    if ([IO.Path]::GetDirectoryName($lab) -ine [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($env:TEMP)) -or
        [IO.Path]::GetFileName($lab) -cnotmatch '^uc-onboarding-tests-[a-f0-9]{32}$') { throw 'Unexpected test directory.' }
    Remove-Item -LiteralPath $lab -Recurse -Force
}
