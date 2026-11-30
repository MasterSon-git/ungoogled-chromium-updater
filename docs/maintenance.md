# Maintenance and recovery

For installation and everyday use, see the [README](../README.md). Use the same Windows account as Chromium. Close Chromium normally before installation, backup or recovery.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| Setup cannot find PowerShell or 7-Zip | Install the requested official prerequisite in its default location and reopen Setup. See [initial setup](releases.md#initial-setup-verification) and [MV2 requirements](#manifest-v2-compatibility). |
| Windows blocks Setup | Verify the source ZIP, unblock it and extract again to a new local folder. If a configured execution policy blocks scripts, contact your administrator on a managed PC. |
| Setup or launcher reports interrupted installation | Follow [updater recovery](#updater-maintenance-and-recovery) or [browser recovery](#recover-an-interrupted-installation). Preserve existing files and records. |
| Chromium is open or an updater check is active | Close Chromium manually if requested; let the updater finish before retrying. Opening Chromium directly bypasses the updater. |
| Extension prompt is missing or declined | Follow the [extension installation instructions](extensions.md#install-a-verified-update). |
| Update check repeatedly fails | Check your internet connection, download source, system time, free disk space and access to the updater folder. Read the console and local logs. |
| Backup or compatibility verification fails | Do not bypass the checks. See [backups](#backup-verification) or [MV2 compatibility](#manifest-v2-compatibility). |

## Notifications and logs

After a successful check, the updater skips further checks that day. Items needing your attention are checked again after two hours, postponed updates after 15 minutes and failed checks after 30 minutes, on the next launch. A new day, forced check or invalid `state.json` triggers a fresh check. Waiting extension prompts may resume earlier.

The Chrome Stable version gap, an unavailable comparison and changes to built-in browser components are informational. They do not prevent an otherwise valid browser update. A failed updater self-update does not reset a completed daily browser and extension check. Logs are local (see [storage](#local-storage)).

## Configuration

Edit `%LOCALAPPDATA%\UngoogledChromiumUpdater\config.json` only while idle. See [config.example.json](../config.example.json).

| Setting | Meaning |
| --- | --- |
| `browserPath` / `userData` | Local chrome.exe and profile root. Installer updates require the registered standard per-user layout under `%LOCALAPPDATA%\Chromium`. |
| `architecture` | Installed browser architecture: `x64`, `arm64` or `x86`. |
| `browserArgs` | Array of arguments common to every launch; omit duplicates already passed by shortcuts. |
| `selfUpdateEnabled` | Defaults to `true`; set `false` to pause updater downloads. |
| `updaterChannel` | `Stable` (default) accepts stable releases; `Staging` also accepts prereleases. Only higher versions install, so returning to Stable may require waiting. Browser and extension channels remain stable. |
| `browserUpdateMode` | `Automatic` for new installations, or `Manual` for per-release approval. |
| `browserTrust` / `browserApproval` | Installer trust settings and optional per-release approval (below). |
| `extensions` | Approved additional Store IDs; see [extension sources](extensions.md#approved-sources-and-permissions). |

To withdraw permission for the updater's process-only RemoteSigned policy, delete `allow-default-remotesigned.json` while the updater is idle. Windows and persistent PowerShell settings are unchanged.

### Browser update policy

Automatic mode installs updates that pass verification when Chromium is closed. In Manual mode, stage the installer (`-Stage`), review its release and Authenticode status, enter the exact printed `tag` and `sha256` in `browserApproval`, then run `-Apply -NoLaunch`. Both modes enforce the same verification and compatibility checks.

The example configuration sets `allowUnsigned: true` and `signerSha256: null`. Review [the distribution trust policy](../SECURITY.md#browser-and-extension-updates) first. Signed installers require a valid signature and independently approved certificate SHA-256 in `signerSha256`.

For an old configuration containing `installOnLaunch`, run `.\src\Setup.ps1 -Install` from source you have [verified](releases.md#initial-setup-verification). Setup retains `config.legacy.json`, changes either legacy launch setting to Manual and carries over the exact tag and hash. Previous approvals for unsigned installers, signer pins, patch-gap acceptance and MV2 test results do not carry over. Check the new trust settings (unsigned installers are blocked by default after migration), run `-Stage -TestCompatibility` and explicitly select Automatic if desired.

Setup can identify an existing installation without running the installer if the old approval, signing policy, successful installation log, official release data, Windows registration and installed file hashes (including `setup.exe`) all match. Keep the old log and configuration until migration is verified.

The updater compares Chromium version then numeric Windows packaging revision. An unknown installed revision (including after external repair or loss of evidence) blocks same-version packaging updates until a higher Chromium version arrives; a different download for a previously recorded tag or an older release requires manual attention.

## Start menu shortcut and taskbar pin

Setup and successful self-update maintain the **Chromium Updater** Start menu entry. Windows pinning/unpinning is manual. Chromium retains its own window identity and existing pin.

To integrate existing Desktop and Start menu Chromium shortcuts, rerun installed `app\Setup.ps1 -Integrate`. It backs up original shortcuts and preserves arguments, icons and working directories. This also retries creation of the updater entry or refreshes its icon after a `browserPath` change. If Setup reports an edited shortcut or one it did not create, check it before retrying. Direct `chrome.exe` launches, the native Chromium pin, HTTP/HTTPS handlers and file associations remain unchanged.

On uninstall, Setup removes its own unchanged shortcut and restores unchanged integrated Chromium shortcuts. If a shortcut was edited, check its backup in `shortcut-backups` before restoring it manually. See the [README](../README.md#uninstall-or-get-help) for normal uninstall/reinstall.

## Advanced commands

Use PowerShell 7.5 or newer. From a [verified source download](releases.md#initial-setup-verification), `.\src\Setup.ps1 -Install` installs or repairs the updater (not guided browser setup). Existing installations predating self-update need this once. Verify release packages first using the [release procedure](releases.md#verify-and-reinstall).

Choose only the command you need.

```powershell
$updater = Join-Path $env:LOCALAPPDATA 'UngoogledChromiumUpdater'
$update = Join-Path $updater 'app\Update.ps1'
& $update -Force
& $update -CheckOnly -VerifyCurrent
& $update -Stage
& $update -Stage -TestCompatibility
& $update -Apply -NoLaunch
& $update -RetryExtensionUpdates
& (Join-Path $updater 'app\Setup.ps1') -Integrate
```

- `-Force` runs a check now and normally launches Chromium. `-CheckOnly` verifies extension candidates in memory; `-VerifyCurrent` compares installed registrations and audited manifest fields with the signed package when available.
- `-Stage` saves verified CRXs and verifies the available installer or unknown installed revision; `-TestCompatibility` requires `-Stage` and runs the isolated MV2 test. Check-only and Stage leave installed updater, browser, production profiles and daily state untouched.
- `-Apply -NoLaunch` applies an update that passes verification and any required approval without launching Chromium; `-RetryExtensionUpdates` requires a normal browser launch. Advanced uninstall: installed `app\Setup.ps1 -Uninstall` or `.\src\Setup.ps1 -Uninstall` from verified source.
- For quiet shortcut use, pass URLs and browser arguments directly to `app\ChromiumUpdater.exe`. From PowerShell, e.g. `& $update -Force -BrowserArguments @('--profile-directory=Default','https://example.com/')`.

Normal maintenance exit codes: 0 completed, 1 failed, 2 action required or deferred. See backup-specific codes below.

## Backup verification

Before updating, the updater copies the full Application and User Data trees using Robocopy and compares paths/file metadata. It also hashes the closed source before copying and checks both source and backup against that record. Copy, hash or read errors, missing/changed files in scope or an observed browser restart block installation.

The `sha256-v1` scope includes primary file contents:

- Every Application file, including the browser, installer and assets.
- User Data's `Local State`; each top-level profile's `Preferences`, `Secure Preferences`, `Bookmarks`, `Bookmarks.bak`, `Current Session`, `Current Tabs`, `Last Session` and `Last Tabs`.
- `History`, `Login Data`, `Login Data For Account`, `Web Data`, `Account Web Data`, `Cookies` and `Network\Cookies` in each profile, including present SQLite journal, WAL and SHM files.
- Each profile's `Sessions`, `Extensions`, `Extension State`, `Extension Rules`, `Extension Scripts`, `Local Extension Settings`, `Sync Extension Settings` and `Managed Extension Settings` trees.

Other profile contents (e.g. IndexedDB, website storage and caches) receive the full-tree metadata comparison, not content hashes.

Allow disk space for one full `backups\incomplete` copy alongside two normally retained completed snapshots. A backup is marked complete only after verification; `complete.json` records the version, time and hashes. Failed copying or pruning preserves completed snapshots; the next attempt must clean up safely. A recovery marker prevents backup rotation. If cleanup fails, check for open files or redirected paths while idle; preserve completed copies and records.

## Manifest V2 compatibility

Installed MV2 extensions (even disabled) and unknown manifest versions require the compatibility test. If the updater cannot read the extension list, it does not install a browser update. Same-version packaging updates verify the installer payload even for MV3-only profiles.

Install [official 7-Zip](https://www.7-zip.org/download.html) in default Program Files (matching EXE/DLL, 26.06 or newer); allow at least 2 GiB free on the updater drive for extraction. Run `-Stage -TestCompatibility` to test the verified installer with the latest stable signed full uBlock Origin CRX in a disposable profile.

- **Pass:** the update can proceed if all other checks pass. The result is reused only for the same installer, CRX and test version.
- **Incompatible:** background initialization or filtering failed.
- **Inconclusive:** supported payload or MV2 result could not be established.
- **Operational failure:** verification, resource, timeout or cleanup error.

The test loads unpacked full uBlock Origin and checks that blocked requests fail and an allowed request succeeds. It does not test signed installation or other MV2 extensions. After installation, the updater checks the browser files and compares the installed uBlock Origin ID, version and manifest in each profile against the tested package. Older, legacy or unverifiable copies are not reported as compatible. Pending extension updates do not prevent a browser security update that passes the other checks. Normal update checks use the latest stable extension release; first-run verification may use a specific installed version.

If the test does not pass, fix the reported problem and retry. If `mv2-work` remains, close its isolated Chromium manually, verify test processes have exited, then remove that workspace while idle. The updater cannot override a failed compatibility test. Switch to Manual to pause automatic installation. If you choose to update outside the updater, test the exact installer and extensions in a disposable Windows environment, verify the installer hash and applicable signature, close Chromium and back up Application and User Data before running the official installer. Verify the resulting version and profiles; the revision may then be unknown.

## Updater maintenance and recovery

If first-run setup stopped before the browser recovery marker was written, reopen Setup from the same verified download to resume saved choices. After uninstalling, use the same or a newer version of Setup to reinstall with your saved settings. If Setup reports an incomplete uninstall, leftover updater files or an interrupted browser installation, preserve `updater-uninstalled.json` and follow the recovery instructions.

If downloading or verifying an updater update fails, the current version stays active. Replacement errors restore the previous version, but an interruption during replacement can leave `app` missing, the previous version in `updater-previous-app` and the new version in `updater-work\next-app`.

For damaged, ambiguous or interrupted updater installs:

1. Wait for updater operations to finish. Keep the updater folder, especially the previous version, configuration, `updater-uninstalled.json`, `onboarding.json` and recovery records.
2. Run `Setup.ps1 -Install` from a trusted checkout or the [verified signed package](releases.md#verify-and-reinstall) of the intended version. Manual installation restores the launcher at its original path and the updater scripts. Prefer the same or a newer version; installing an older version may restore an old signing key. If this fails, keep the files and seek help rather than removing recovery evidence.
3. If `installation.json` remains, follow browser recovery before launching. Recheck the updater shortcut and settings; pause self-updates with `selfUpdateEnabled` if investigating a release.

## Recover an interrupted installation

Keep Chromium closed and verify the installer/setup processes have exited. The updater blocks its own browser starts while `installation.json` exists.

**First installation:** a marker with `Fresh: true` has no prior browser backup. Reopen Setup from the same verified download; it verifies the exact release, registered installation and full payload before saving the marker as `installation-recovered-*.json`. If verification fails, keep the marker, browser files and user data. Check the downloaded installer and installation log, repair the exact recorded release and reopen Setup without deleting the marker.

**Update of an existing browser:**

1. Read `installation.json` and preserve its matching backup. Check `complete.json` for version and scope. Verify a `sha256-v1` backup using the command below; if it fails, preserve it for diagnosis and inspect another completed backup. Legacy copies have only the older Robocopy evidence.
2. Check `chrome.exe`, registered Chromium version, `new_chrome.exe` and installer errors (possibly `chromium_installer.log` in the Windows temp directory). If incomplete, repair with the same or a newer verified official installer while closed. Match the staged tag and SHA-256 to the marker where available and verify the resulting version, registration and profile integrity.
3. Only after verification, move `installation.json` aside within private storage. Launch through the updater and check profiles, extension status and filtering. Keep the marker and backup until validation succeeds.

Read-only backup verification:

```powershell
$updater = Join-Path $env:LOCALAPPDATA 'UngoogledChromiumUpdater'
$marker = Get-Content -LiteralPath (Join-Path $updater 'installation.json') -Raw | ConvertFrom-Json
& (Join-Path $updater 'app\Update.ps1') -VerifyBackup $marker.Backup
```

Returns 0 for matching scope, 1 for failure, 2 for a legacy backup without saved hashes. Does not launch, restore or clear the marker.

Rollback is never automatic. Older browsers can reintroduce vulnerabilities or be incompatible with migrated profiles. If restoration is unavoidable, preserve current files and restore the matching Application and User Data snapshot together under the same Windows user and original paths; verify registration and associations before resuming.

## Local storage

All paths are relative to `%LOCALAPPDATA%\UngoogledChromiumUpdater`. Keep this directory private.

| Path | Purpose |
| --- | --- |
| `app`, `app/updater-slot.json`, `updater-a`, `updater-b` | Installed entry points and active/alternate workers |
| `updater-work`, `updater-previous-app` | Temporary activation and retained previous app |
| `updater-uninstalled.json`, `onboarding.json` | Uninstall status, setup choices and progress |
| `config.json`, `config.legacy.json` | Current and original migrated settings |
| `state.json`, `browser-release.json` | Daily check/extension state and verified browser release evidence |
| `mv2-pass.json`, `mv2-work` | Cached test pass and disposable test workspace |
| `logs` | Local daily logs; rotated at 512 KiB, retained up to 30 days after later checks |
| `downloads`, `extension-packages` | Staged browser and extension artifacts |
| `backups`, `installation.json` | Completed/incomplete backups and installer recovery marker |
| `shortcut-backups`, `updater-shortcut.json` | Original shortcuts and ownership record |
