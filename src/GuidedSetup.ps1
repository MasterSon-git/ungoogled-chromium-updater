function Confirm-SetupChoice([string]$Prompt) {
    ([string](Read-Host "$Prompt [y/N]")).Trim() -ieq 'y'
}

function Get-WindowsArchitecture {
    $architecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
    if ($architecture -cnotin 'x86','x64','arm64' -or ![OperatingSystem]::IsWindowsVersionAtLeast(10)) {
        throw 'Setup requires supported x64, ARM64 or x86 Windows 10 or newer.'
    }
    $architecture
}

function Get-SetupConfig {
    $path = Join-Path $PSScriptRoot 'config.example.json'
    if (![IO.File]::Exists($path)) { $path = Join-Path $PSScriptRoot '../config.example.json' }
    $config = Read-Json $path
    $config.browserPath = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Chromium\Application\chrome.exe'
    $config.userData = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Chromium\User Data'
    $config.architecture = Get-WindowsArchitecture
    $config
}

function Get-GuidedBrowser($Config) {
    Assert-StandardBrowserPath $Config
    Assert-LocalPath $Config.browserPath
    if (Test-MachineChromium) { throw 'A machine-wide Chromium installation or registration was found. Guided setup supports per-user installations.' }
    if (![IO.File]::Exists($Config.browserPath)) {
        Assert-FreshBrowserTarget $Config
        return @{ Kind = 'Fresh'; Architecture = $Config.architecture }
    }
    $architecture = Get-PeArchitecture $Config.browserPath
    $version = Get-BrowserVersion $Config.browserPath $architecture
    Assert-RegisteredInstall $Config $version
    $stagedExe = Join-Path ([IO.Path]::GetDirectoryName($Config.browserPath)) 'new_chrome.exe'
    if (Test-Path -LiteralPath $stagedExe) { throw 'Found a partial Chromium installation. Review recovery before running Setup again.' }
    @{ Kind = 'Existing'; Architecture = $architecture; Version = $version }
}

function Get-SetupBrowserCandidates($Browser) {
    if ($Browser.Kind -ceq 'Fresh') { return (Get-WindowsCandidate $Browser.Architecture) }
    $uri = "https://api.github.com/repos/$script:WindowsRepo/releases?per_page=100"
    $bytes = Invoke-TrustedGet $uri @('api.github.com') 16MB 30
    $releases = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json -AsHashtable -NoEnumerate
    if ($releases -isnot [array] -or $releases.Count -gt 100) { throw 'Unexpected Windows release history.' }
    foreach ($release in $releases) {
        if ($release['draft'] -or $release['prerelease'] -or $release['tag_name'] -cnotlike "$($Browser.Version)-*") { continue }
        Assert-StableRelease $release $script:WindowsRepo
        $assetName = "ungoogled-chromium_$($release.tag_name)_installer_$($Browser.Architecture).exe"
        if (@($release.assets | Where-Object { $_.name -ceq $assetName }).Count) {
            Get-WindowsCandidate $Browser.Architecture $release
        }
    }
}

function Confirm-SetupArchiveTool([bool]$NewPlan) {
    try {
        $tool = Get-BrowserArchiveTool
    } catch {
        Write-Host $_.Exception.Message
        if (Confirm-SetupChoice 'Open the official 7-Zip download page?') { Start-Process 'https://www.7-zip.org/download.html' }
        return $false
    }
    !$NewPlan -or !$tool.Unsigned -or (Confirm-SetupChoice 'The 7-Zip installation in Program Files includes an unsigned binary. Confirm you installed it from the official 7-Zip site and trust it to inspect the browser package?')
}

function Get-SetupProfile($Config) {
    Assert-LocalPath $Config.userData
    if (!(Test-Path -LiteralPath $Config.userData)) { return 'Default' }
    $localState = Join-Path $Config.userData 'Local State'
    Assert-LocalPath $localState
    $lastUsed = if ([IO.File]::Exists($localState)) { (Read-Json $localState)['profile']?['last_used'] }
    if (Test-OnboardingProfile $Config.userData $lastUsed) { return $lastUsed }
    if (Test-OnboardingProfile $Config.userData 'Default') { return 'Default' }
    throw 'Setup could not identify a regular Chromium profile. Open the intended profile, close Chromium, and run Setup again.'
}

function New-SetupPlan($Config, $Browser) {
    if ($Browser.Kind -ceq 'Fresh' -and !(Confirm-SetupChoice "Install the latest official stable Ungoogled Chromium ($($Browser.Architecture)) for this Windows account?")) {
        return
    }
    if ($Browser.Kind -ceq 'Existing' -and !(Confirm-SetupChoice "Verify and use the existing per-user Chromium $($Browser.Version) ($($Browser.Architecture))?")) {
        return
    }
    Write-Host 'Automatic browser updates trust the official Ungoogled Chromium Windows publisher on GitHub. The updater checks the published SHA-256 and file size. The official installer can be unsigned, so these checks do not independently authenticate the publisher.'
    if (!(Confirm-SetupChoice 'Accept this policy for setup and future automatic browser updates?')) { return }
    if (!(Confirm-SetupArchiveTool $true)) { return }
    $profile = Get-SetupProfile $Config
    $inventory = @(if (Test-Path -LiteralPath $Config.userData) { Get-ExtensionInventory $Config.userData })
    $offers = Get-OnboardingOffers
    $choices = @{}
    Write-Host "Optional extensions for Chromium profile $profile. You will confirm any installation in Chromium."
    foreach ($channel in $offers.Keys) {
        $ids = @($offers[$channel].Id)
        if ($channel -ceq 'Ubo') { $ids += $script:OldUboId }
        $status = if (@($inventory | Where-Object { $_.Profile -ceq $profile -and $_.Id -cin $ids }).Count) {
            Write-Host "$($offers[$channel].Name) has an existing registration in this profile."
            'Existing'
        } else {
            $explanation = if ($channel -ceq 'Ubo') { 'Blocks ads and trackers using the full Manifest V2 extension.' }
                else { 'Helps you install extensions from the Chrome Web Store in Ungoogled Chromium.' }
            Write-Host $explanation
            if (Confirm-SetupChoice "Choose $($offers[$channel].Name)?") { 'Pending' } else { 'Declined' }
        }
        $choices[$channel] = @{ Status = $status }
    }
    @{ Schema = 1; Phase = 'Browser'; Browser = $Browser.Kind; Architecture = $Browser.Architecture
        BrowserVersion = $(if ($Browser['Version']) { $Browser.Version.ToString() })
        Profile = $profile; Choices = $choices }
}

function Test-GuidedBrowserRecord([string]$Root, $Config) {
    $path = Join-Path $Root 'browser-release.json'
    Assert-LocalPath $path
    if (![IO.File]::Exists($path)) { return $false }
    $record = Read-Json $path
    $version = (Convert-WindowsTag $record['Tag']).Version
    if ($record['Architecture'] -cne $Config.architecture -or $record['Digest'] -cnotmatch '^[a-fA-F0-9]{64}$' -or
        $record['Identity'] -cnotmatch '^[a-fA-F0-9]{64}$' -or
        (Get-BrowserVersion $Config.browserPath $Config.architecture) -ne $version -or
        $record.Identity -cne (Get-InstalledBrowserIdentity $Config $version)) {
        throw 'The verified setup browser changed. Review browser recovery before reopening Setup.'
    }
    if (Test-MachineChromium) { throw 'A machine-wide Chromium installation or registration was found.' }
    Assert-RegisteredInstall $Config $version
    $true
}

function Install-GuidedBrowser([string]$Root, $Config, $Plan, $Browser) {
    if (Test-BrowserBusy $Config) { throw 'Close Chromium manually and then reopen Setup.' }
    $fresh = $Browser.Kind -ceq 'Fresh'
    $application = if (!$fresh) { [IO.Path]::GetDirectoryName($Config.browserPath) }
    foreach ($candidate in (Get-SetupBrowserCandidates $Browser)) {
        $artifact = Get-BrowserArtifact $Root $candidate
        Assert-BrowserTrust $Config.browserTrust $artifact
        $needsMv2 = $Plan.Choices.Ubo.Status -ceq 'Pending'
        $test = Get-BrowserCompatibility $Root $candidate $artifact $needsMv2 -IncludeSetup -MatchApplication $application
        if ($test.Status -ceq 'PayloadMismatch') { continue }
        if ((!$needsMv2 -and $test.Status -cne 'Pass') -or (!$fresh -and !$test['Files'])) {
            throw "Browser payload verification failed. $($test.Detail)"
        }
        $compatibility = $null
        if ($needsMv2) {
            Write-Status INFO "Full uBlock Origin test $($test.Status). $($test.Detail)"
            if ($test.Status -cne 'Pass') {
                if (!(Confirm-SetupChoice 'Continue setup without full uBlock Origin?')) { return $false }
                $Plan.Choices.Ubo = @{ Status = 'Declined' }
            } else {
                $compatibility = @{ UboVersion = $test.UboVersion; UboDigest = $test.UboDigest }
                $Plan.Choices.Ubo.Version = $test.UboVersion
                $Plan.Choices.Ubo.Digest = $test.UboDigest
            }
            Save-Onboarding $Root $Plan
        }
        if (!$test['Files']) {
            $test = Get-BrowserCompatibility $Root $candidate $artifact $false -IncludeSetup
            if ($test.Status -cne 'Pass') { throw "Browser payload verification failed. $($test.Detail)" }
        }
        if ($fresh) {
            $status = Install-BrowserCandidate $Root $Config $null $candidate $artifact $test.Files $compatibility -Fresh
            if ($status -ceq 'Deferred') { throw 'Close Chromium manually and then reopen Setup.' }
        } else {
            if (Test-BrowserBusy $Config) { throw 'Close Chromium manually and then reopen Setup.' }
            Assert-RegisteredInstall $Config $candidate.Version
            $identity = Get-InstalledBrowserIdentity $Config $candidate.Version $test.Files
            if (!$identity) { throw 'The existing browser changed during verification.' }
            Write-BrowserRelease $Root $candidate $identity $compatibility
        }
        Write-Status ' OK ' "Verified the per-user Ungoogled Chromium release $($candidate.Tag)."
        return $true
    }
    throw 'The registered browser did not match an available official Ungoogled Chromium installer. Keep the existing installation and use the maintenance instructions.'
}

function Complete-InterruptedFreshInstall([string]$Root, $Config, $Plan, [string]$Pending) {
    $marker = Read-Json $Pending
    if ($marker['Fresh'] -ne $true -or $marker['Digest'] -cnotmatch '^[a-fA-F0-9]{64}$' -or
        (Convert-WindowsTag $marker['Tag']).Version.ToString() -cne $marker['Candidate']) {
        throw 'The interrupted first installation record is invalid. Follow browser recovery.'
    }
    $browser = Get-GuidedBrowser $Config
    if ($browser.Kind -cne 'Existing' -or $browser.Architecture -cne $Plan.Architecture -or
        $browser.Version.ToString() -cne $marker.Candidate) {
        throw 'Setup could not verify a completed first browser installation. Preserve the recovery record and follow browser recovery.'
    }
    $candidate = Get-WindowsCandidate $Plan.Architecture (Get-StableRelease $script:WindowsRepo $marker.Tag)
    if ($candidate.Digest -ine $marker.Digest) { throw 'The original installer metadata changed. Follow browser recovery.' }
    $filter = "Name='$($candidate.Name)'"
    if (Test-BrowserBusy $Config) { throw 'Close Chromium manually and then reopen Setup.' }
    if (Get-CimInstance Win32_Process -Filter $filter -OperationTimeoutSec 10) { throw 'Wait for the Chromium installer to exit, then reopen Setup.' }
    if (!(Confirm-SetupArchiveTool $false)) { return $false }
    $artifact = Get-BrowserArtifact $Root $candidate
    Assert-BrowserTrust $Config.browserTrust $artifact
    $test = Get-BrowserCompatibility $Root $candidate $artifact $false -IncludeSetup
    if ($test.Status -cne 'Pass' -or !(Test-BrowserPayload ([IO.Path]::GetDirectoryName($Config.browserPath)) $test.Files)) {
        throw 'The interrupted installation does not match the verified payload. Follow browser recovery.'
    }
    $ubo = $Plan.Choices.Ubo
    $compatibility = $marker['Mv2']
    if ($ubo.Status -ceq 'Pending' -and (!$compatibility -or $compatibility.UboVersion -cne $ubo['Version'] -or
        $compatibility.UboDigest -ine $ubo['Digest'])) { throw 'The saved compatibility evidence does not match the first-run choice.' }
    if ((Test-BrowserBusy $Config) -or (Get-CimInstance Win32_Process -Filter $filter -OperationTimeoutSec 10)) {
        throw 'Wait for the installer and close Chromium manually before reopening Setup.'
    }
    Assert-RegisteredInstall $Config $candidate.Version
    $identity = Get-InstalledBrowserIdentity $Config $candidate.Version $test.Files
    if (!$identity) { throw 'The installed browser changed during recovery verification.' }
    Write-BrowserRelease $Root $candidate $identity $compatibility
    $archive = Join-Path $Root ("installation-recovered-" + [guid]::NewGuid().ToString('N') + '.json')
    [IO.File]::Move($Pending, $archive)
    Write-Status ' OK ' "Verified the completed browser installation $($candidate.Tag) and saved its recovery record."
    $true
}

function Invoke-GuidedReinstall([string]$Root, [string]$Receipt, [string]$Pending) {
    $removed = try {
        if (![IO.File]::Exists($Receipt) -or (Get-Item -LiteralPath $Receipt).Length -gt 512) { throw 'Invalid receipt.' }
        $record = Read-Json $Receipt
        if ($record -isnot [Collections.IDictionary] -or $record['Schema'] -ne 1 -or
            $record['Status'] -cne 'Removed' -or $record['Version'] -isnot [string]) { throw 'Invalid receipt.' }
        $version = Convert-UpdaterVersion $record.Version
        if ($version.HasBuild) { throw 'Invalid receipt version.' }
        $version
    } catch { throw 'Setup could not confirm a completed uninstall. Keep the existing files and follow the updater recovery instructions.' }
    Assert-UpdaterFilesAbsent $Root
    if (Test-Path -LiteralPath $Pending) {
        throw 'A browser installation was interrupted. Follow browser recovery in docs/maintenance.md before reinstalling the updater.'
    }
    if (![IO.File]::Exists((Join-Path $Root 'config.json'))) {
        throw 'The saved updater configuration is missing. Follow the updater recovery instructions.'
    }
    $plan = Read-Onboarding $Root
    if ($plan -and $plan.Phase -cne 'Ready') { throw 'First-run setup is incomplete. Follow the updater recovery instructions.' }
    $sourceVersion = Get-UpdaterVersion (Join-Path $PSScriptRoot 'Updater.version')
    if ((Compare-UpdaterVersion $sourceVersion $removed) -lt 0) {
        throw "Open the reviewed Setup for updater $($removed.Text) or newer to reinstall."
    }
    Write-Host 'Chromium Updater was previously removed. Setup can reinstall the updater and reuse your saved settings.'
    if (!(Confirm-SetupChoice "Reinstall Chromium Updater $($sourceVersion.Text) for this Windows account?")) { return }
    Install-LauncherFiles $Root -PreserveConfiguration
    try { Set-UpdaterShortcut $Root -Require }
    catch {
        Remove-LauncherDirectory $Root (Join-Path $Root 'app')
        throw
    }
    [IO.File]::Delete($Receipt)
    Write-Host 'Chromium Updater was reinstalled. Open Chromium Updater from Start.'
}

function Invoke-GuidedSetup([string]$Root) {
    $configPath = Join-Path $Root 'config.json'
    $app = Join-Path $Root 'app'
    $exe = Join-Path $app 'ChromiumUpdater.exe'
    $pending = Join-Path $Root 'installation.json'
    $receipt = Join-Path $Root 'updater-uninstalled.json'
    foreach ($path in $configPath,$exe,$pending,$receipt) { Assert-LocalPath $path }
    if (Test-Path -LiteralPath $receipt) {
        Invoke-GuidedReinstall $Root $receipt $pending
        return
    }
    if ([IO.File]::Exists($exe)) {
        Write-Host 'Chromium Updater is installed for this Windows account.'
        if (([string](Read-Host 'Type U to uninstall Chromium Updater, or press Enter to continue')).Trim() -ieq 'u') {
            Write-Host 'Setup will remove the updater and its owned entry in Start and restore any unchanged integrated Chromium shortcuts.'
            Write-Host 'Chromium, your profiles, private updater settings, and recovery files will be kept. Unpin Chromium Updater from the taskbar yourself.'
            if (Confirm-SetupChoice 'Uninstall Chromium Updater for this Windows account?') {
                $plan = Read-Onboarding $Root
                if ($plan -and $plan.Phase -cne 'Ready') { throw 'First-run setup is incomplete. Follow the updater recovery instructions.' }
                Remove-UpdaterInstallation $Root -RequireReceipt
                [void](Read-Host 'Press Enter to close Setup')
            }
            return
        }
    }
    $plan = Read-Onboarding $Root
    $recover = Test-Path -LiteralPath $pending
    if ($recover -and (!$plan -or $plan.Phase -cne 'Browser' -or $plan.Browser -cne 'Fresh' -or
        ![IO.File]::Exists($configPath))) {
        throw 'A browser installation was interrupted. Follow the recovery instructions in docs/maintenance.md before launching Chromium.'
    }
    if (!$plan) {
        $files = @(Get-ChildItem -LiteralPath $Root -Force | Where-Object {
            $_.Name -cne 'update.lock' -and ($_.PSIsContainer -or $_.Name -cnotmatch '^onboarding\.json\.[a-f0-9]{32}\.tmp$')
        })
        if ($files.Count) {
            if ([IO.File]::Exists($configPath) -and [IO.File]::Exists($exe)) {
                $active = Get-UpdaterSlot $Root
                if (![IO.File]::Exists((Join-Path $active.Directory 'Worker.ps1'))) {
                    throw 'The installed updater is incomplete. Follow updater recovery in docs/maintenance.md.'
                }
                Write-Host 'Chromium Updater is already installed. Open Chromium Updater from Start.'
                return
            }
            throw 'Found an incomplete updater installation or existing settings. Preserve those files and follow updater recovery in docs/maintenance.md.'
        }
        $config = Get-SetupConfig
        $browser = Get-GuidedBrowser $config
        if (Test-BrowserBusy $config) { throw 'Close Chromium manually and then reopen Setup.' }
        $plan = New-SetupPlan $config $browser
        if (!$plan) { return }
        Save-Onboarding $Root $plan
    }
    if ($plan.Phase -ceq 'Ready') {
        if (![IO.File]::Exists($configPath) -or ![IO.File]::Exists($exe)) {
            throw 'Found an incomplete updater installation. Follow updater recovery in docs/maintenance.md.'
        }
        Set-UpdaterShortcut $Root -Require
        Write-Host 'Setup is complete. Open Chromium Updater from Start.'
        return
    }
    if (![IO.File]::Exists($configPath)) {
        if ($plan.Phase -cne 'Browser') { throw 'The saved updater configuration is missing. Follow updater recovery.' }
        $config = Get-SetupConfig
        $config.architecture = $plan.Architecture
        Write-Json $configPath $config
    }
    $config = Read-Config $Root
    Assert-StandardBrowserPath $config
    if ($config.architecture -cne $plan.Architecture -or @($config.browserArgs).Count -or
        $config.browserUpdateMode -cne 'Automatic') { throw 'Configuration changed during guided setup. Follow the maintenance instructions.' }
    if ($recover -and !(Complete-InterruptedFreshInstall $Root $config $plan $pending)) { return }
    if (!(Test-GuidedBrowserRecord $Root $config)) {
        if ($plan.Phase -cne 'Browser' -or (Test-Path -LiteralPath $app)) { throw 'The verified browser record is missing. Follow browser recovery.' }
        $browser = Get-GuidedBrowser $config
        if ($browser.Kind -cne $plan.Browser -or $browser.Architecture -cne $plan.Architecture -or
            ($browser.Kind -ceq 'Existing' -and $browser.Version.ToString() -cne $plan['BrowserVersion'])) {
            throw 'The Chromium installation changed during setup. Follow browser recovery.'
        }
        if (!(Confirm-SetupArchiveTool $false)) { return }
        if (!(Install-GuidedBrowser $Root $config $plan $browser)) { return }
    }
    $plan.Phase = 'Launcher'
    Save-Onboarding $Root $plan
    if (![IO.File]::Exists($exe)) {
        if (Test-Path -LiteralPath $app) { throw 'The updater app folder is incomplete. Follow updater recovery.' }
        Install-LauncherFiles $Root
    }
    Set-UpdaterShortcut $Root -Require
    $plan.Phase = 'Ready'
    Save-Onboarding $Root $plan
    Write-Host 'Setup is complete. Open Chromium Updater from Start.'
}
