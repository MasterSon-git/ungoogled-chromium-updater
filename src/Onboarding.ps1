function Get-OnboardingOffers {
    [ordered]@{
        Ubo = @{ Id = $script:UboId; Name = 'full uBlock Origin'; CancelKey = '1' }
        WebStoreHelper = @{ Id = $script:WebStoreId; Name = 'Chromium Web Store by NeverDecaf'; CancelKey = '2' }
    }
}

function Test-OnboardingProfileName([string]$Name) {
    $Name -cmatch '^(?:Default|Profile [1-9][0-9]*)$'
}

function Test-OnboardingProfile([string]$Data, [string]$Name) {
    if (!(Test-OnboardingProfileName $Name)) { return $false }
    $preferences = Join-Path $Data "$Name\Preferences"
    Assert-LocalPath $preferences
    [IO.File]::Exists($preferences)
}

function Read-Onboarding([string]$Root) {
    $path = Join-Path $Root 'onboarding.json'
    Assert-LocalPath $path
    if (!(Test-Path -LiteralPath $path)) { return }
    if ((Get-Item -LiteralPath $path).Length -gt 16KB) { throw 'The first-run setup record is invalid.' }
    $plan = Read-Json $path
    if ($plan['Schema'] -ne 1 -or $plan['Phase'] -cnotin 'Browser','Launcher','Ready' -or
        $plan['Browser'] -cnotin 'Fresh','Existing' -or $plan['Architecture'] -cnotin 'x86','x64','arm64' -or
        !(Test-OnboardingProfileName $plan['Profile']) -or $plan['Choices'] -isnot [Collections.IDictionary] -or
        ($plan.Browser -ceq 'Existing' -and $plan['BrowserVersion'] -cnotmatch '^\d{1,6}(?:\.\d{1,6}){3}$') -or
        $plan.Choices.Count -ne 2) { throw 'The first-run setup record is invalid.' }
    foreach ($channel in 'Ubo','WebStoreHelper') {
        $choice = $plan.Choices[$channel]
        if ($choice -isnot [Collections.IDictionary] -or $choice['Status'] -cnotin 'Pending','Declined','Installed','Existing' -or
            ($choice['Version'] -and ($choice.Version -cnotmatch '^\d{1,6}(?:\.\d{1,6}){2,3}$' -or
                $choice['Digest'] -cnotmatch '^[a-f0-9]{64}$')) -or
            (!$choice['Version'] -and $choice['Digest']) -or
            ($choice['Submitted'] -and !$choice['Version'])) { throw 'The first-run extension record is invalid.' }
    }
    $plan
}

function Save-Onboarding([string]$Root, $Plan) {
    Write-Json (Join-Path $Root 'onboarding.json') $Plan
}

function Cancel-OnboardingChoice([string]$Root, $Plan, [string]$Channel) {
    if (!$Plan -or $Plan.Phase -cne 'Ready' -or $Plan.Choices[$Channel]['Status'] -cne 'Pending') { return }
    # Use a terminal status understood by older workers during manual recovery.
    $Plan.Choices[$Channel].Status = 'Declined'
    $Plan.Choices[$Channel].ClosedReason = 'Canceled'
    Save-Onboarding $Root $Plan
    $offer = (Get-OnboardingOffers)[$Channel]
    Write-Host "[INFO] Canceled the first-run recommendation for $($offer.Name). Manage any open prompt or installed extension in Chromium."
}

function Get-OnboardingRequests($Plan, $State) {
    $requests = @{}
    if (!$Plan -or $Plan.Phase -cne 'Ready') { return $requests }
    $offers = Get-OnboardingOffers
    foreach ($channel in $offers.Keys) {
        $key = "$($Plan.Profile)/$($offers[$channel].Id)"
        $old = $State.Inventory[$key]
        $request = if ($State['OnboardingRequests'] -is [Collections.IDictionary]) { $State.OnboardingRequests[$key] }
        # Older workers stored first-run requests as Pending inventory entries without a registration location.
        if ($old -is [Collections.IDictionary] -and $old['Update'] -ceq 'Pending' -and !$old.Contains('Location')) {
            if (!$request) { $request = $old }
            [void]$State.Inventory.Remove($key)
        }
        if ($request -is [Collections.IDictionary] -and $Plan.Choices[$channel].Status -ceq 'Pending') {
            $requests[$key] = $request
        }
    }
    $requests
}

function Update-OnboardingUboEvidence([string]$Root, $Config, [version]$Installed, $ExtensionCheck = (New-ExtensionCheck $Root)) {
    $path = Join-Path $Root 'browser-release.json'
    Assert-LocalPath $path
    $record = Read-Json $path
    if ($record['Architecture'] -cne $Config.architecture -or $record['Identity'] -cnotmatch '^[a-fA-F0-9]{64}$' -or
        (Convert-WindowsTag $record['Tag']).Version -ne $Installed -or
        $record['Identity'] -cne (Get-InstalledBrowserIdentity $Config $Installed)) {
        throw 'The installed browser no longer matches its verified release record.'
    }
    $candidate = Get-WindowsCandidate $Config.architecture (Get-StableRelease $script:WindowsRepo $record.Tag)
    if ($record['Digest'] -ine $candidate.Digest) { throw 'Published browser metadata changed for the installed release.' }
    $artifact = Get-BrowserArtifact $Root $candidate
    Assert-BrowserTrust $Config.browserTrust $artifact
    $test = Get-BrowserCompatibility $Root $candidate $artifact $true -IncludeSetup -ExtensionCheck $ExtensionCheck
    if ($test.Status -cne 'Pass') { throw "Full uBlock Origin compatibility test $($test.Status). $($test.Detail)" }
    $identity = Get-InstalledBrowserIdentity $Config $Installed $test.Files
    if ($identity -cne $record.Identity) { throw 'The installed browser does not match the tested payload.' }
    $evidence = @{ UboVersion = $test.UboVersion; UboDigest = $test.UboDigest }
    Write-BrowserRelease $Root $candidate $identity $evidence
    $evidence
}

function Get-OnboardingChecks([string]$Root, $Config, [version]$Installed, $Plan, $Inventory, $Previous, [bool]$StagePackages,
    [bool]$Retry, $Observation, $ExtensionCheck = (New-ExtensionCheck $Root)) {
    $candidates = [Collections.Generic.List[object]]::new()
    $result = @{ Status = 'Complete'; Candidates = $candidates; Records = @{}; NeedsReview = $false }
    if (!$Plan -or $Plan.Phase -cne 'Ready') { return $result }
    $profile = $Plan.Profile
    $offers = Get-OnboardingOffers
    foreach ($channel in $offers.Keys) {
        $choice = $Plan.Choices[$channel]
        if ($choice.Status -cne 'Pending') { continue }
        $offer = $offers[$channel]
        $key = "$profile/$($offer.Id)"
        try {
            $registered = @($Inventory | Where-Object { $_.Profile -ceq $profile -and $_.Id -ceq $offer.Id }) |
                Select-Object -First 1
            if ($registered -and $StagePackages -and !$choice['Seen']) {
                $choice.Seen = $true
                Save-Onboarding $Root $Plan
            }
            if (!$registered -and $choice['Seen']) {
                if ($StagePackages) {
                    $choice.Status = 'Existing'
                    $choice.ClosedReason = 'Removed'
                    Save-Onboarding $Root $Plan
                }
                continue
            }
            if (!$registered -and $channel -ceq 'Ubo' -and
                @($Inventory | Where-Object { $_.Profile -ceq $profile -and $_.Id -ceq $script:OldUboId }).Count) {
                if ($StagePackages) {
                    $choice.Status = 'Existing'
                    Save-Onboarding $Root $Plan
                }
                Write-Status INFO 'A legacy uBlock Origin ID is registered. See the extension migration instructions to review it.'
                continue
            }
            $version = $choice['Version']
            $digest = $choice['Digest']
            if ($registered) {
                if ((Get-ExtensionChannel $registered $Config.extensions) -cne $channel -or
                    $registered.Manifest['version'] -cnotmatch '^\d{1,6}(?:\.\d{1,6}){2,3}$') {
                    throw 'The registered source or version is unrecognized. Review it in Chromium.'
                }
                $version = $registered.Manifest['version']
                if ($version -cne $choice['Version']) { $digest = $null }
            }
            if ($channel -ceq 'Ubo' -and !$registered) {
                $evidence = Get-InstalledMv2Evidence $Root $Config $Installed $Observation
                if (!$evidence -and $StagePackages -and $Retry) {
                    $evidence = Update-OnboardingUboEvidence $Root $Config $Installed $ExtensionCheck
                }
                if (!$evidence -or (($evidence.UboVersion -cne $version -or $evidence.UboDigest -ine $digest) -and !$Retry)) {
                    $result.Status = Get-CheckStatus @($result.Status,'Action')
                    $result.NeedsReview = $true
                    Write-Status WARN 'Full uBlock Origin needs a matching compatibility pass. Hold Shift while opening Chromium Updater to retry the test or cancel the recommendation.'
                    continue
                }
                $version = $evidence.UboVersion
                $digest = $evidence.UboDigest
            }
            $asset = Get-CheckedExtensionRelease $channel $version $ExtensionCheck
            if (($version -and $version -cne $asset.Version) -or ($digest -and $digest -ine $asset.Digest)) {
                throw 'Published metadata does not match the requested package version or digest.'
            }
            if ($registered) {
                $verified = Test-ExtensionCandidate $registered $channel $asset $Installed $true '' $ExtensionCheck.Packages $Root
                if ($verified.Update -cne 'Installed') { throw 'The first-run extension registration could not be verified.' }
                if ($StagePackages) {
                    $choice.Status = 'Installed'
                    Save-Onboarding $Root $Plan
                }
                Write-Status ' OK ' "$($offer.Name) $($asset.Version) is registered and matches the signed package."
                continue
            }
            $package = Get-ChannelPackage $asset $offer.Id $channel $ExtensionCheck.Packages $Root
            if ($package.Manifest['minimum_chrome_version'] -and
                (Get-Version $package.Manifest['minimum_chrome_version']) -gt $Installed) {
                throw 'The selected extension requires a newer browser.'
            }
            if ($StagePackages) {
                $path = Save-VerifiedExtensionPackage $Root $offer.Id $asset $package
                if ($choice['Version'] -cne $asset.Version -or $choice['Digest'] -ine $asset.Digest) {
                    $choice.Version = $asset.Version
                    $choice.Digest = $asset.Digest
                    $choice.Submitted = $false
                    Save-Onboarding $Root $Plan
                }
                $record = @{ Update = 'Pending'; OfferedDigest = $asset.Digest }
                if ($choice['Submitted']) { $record.HandoffDigest = $asset.Digest }
                if ($Previous[$key] -and $Previous[$key]['AwaitingPromptDigest'] -ieq $asset.Digest) {
                    $record.AwaitingPromptDigest = $asset.Digest
                }
                $result.Records[$key] = $record
                $candidates.Add(@{ Key = $key; Profile = $profile; Channel = $channel; Path = $path; Asset = $asset
                    Initial = @{ Root = $Root; Plan = $Plan; Choice = $choice; Id = $offer.Id } })
                Write-Status INFO "Verified CRX for $profile. Open it manually in that profile if needed.`n$path" 'The verified first-run CRX is available in private storage.'
            }
            $result.Status = Get-CheckStatus @($result.Status,'Action')
            $detail = if ($choice['Submitted']) { 'is awaiting confirmation in Chromium. Hold Shift while opening Chromium Updater to retry or cancel.' }
                else { 'is ready for a Chromium installation request.' }
            Write-Status INFO "$($offer.Name) $($asset.Version) $detail"
        } catch {
            $result.Status = Get-CheckStatus @($result.Status,'Action')
            $result.NeedsReview = $true
            Write-Status WARN "$($offer.Name) onboarding could not be verified. $($_.Exception.Message) Hold Shift while opening Chromium Updater to retry or cancel." "$($offer.Name) onboarding could not be verified."
        }
    }
    $result
}
