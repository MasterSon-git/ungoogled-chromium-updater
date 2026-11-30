# Maintenance and recovery

For installation and everyday use, see the [README](../README.md). Use the same Windows account as Chromium. Close Chromium normally before installation, backup or recovery.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| Setup cannot find PowerShell or 7-Zip | Install the requested official prerequisite in its default location and reopen Setup. See [initial setup](releases.md#initial-setup-verification) and [MV2 requirements](#manifest-v2-compatibility). |
| Windows blocks Setup | Confirm the ZIP came from the project's Releases page, unblock it and extract again to a new local folder. If a configured execution policy blocks scripts, contact your administrator on a managed PC. |
| Setup or launcher reports interrupted installation | Follow [updater recovery](#updater-maintenance-and-recovery) or [browser recovery](#recover-an-interrupted-installation). Preserve existing files and records. |
| Chromium is open or an updater check is active | Close Chromium manually if requested; let the updater finish before retrying. Opening Chromium directly bypasses the updater. |
| Extension prompt is missing or declined | Follow the [extension installation instructions](extensions.md#install-a-verified-update). |
| Update check repeatedly fails | Check your internet connection, download source, system time, free disk space and access to the updater folder. Read the console and local logs. |
| Backup or compatibility verification fails | Do not bypass the checks. See [backups](#backup-verification) or [MV2 compatibility](#manifest-v2-compatibility). |

## Notifications and logs

After a successful check, further launches are quiet that day. On subsequent launches, the updater retries postponed updates after 15 minutes, failures after 30 minutes and items needing attention after two hours. A new day, forced check or invalid `state.json` triggers a fresh check. Waiting extension prompts may resume sooner.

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

To revoke consent for process-only RemoteSigned, delete `allow-default-remotesigned.json` while idle. Persistent PowerShell policies are unchanged.

### Browser update policy

Automatic mode installs updates that pass verification when Chromium is closed. In Manual mode, stage the installer (`-Stage`), review its release and Authenticode status, enter the exact printed `tag` and `sha256` in `browserApproval`, then run `-Apply -NoLaunch`. Both modes enforce the same verification and compatibility checks.

The example configuration sets `allowUnsigned: true` and `signerSha256: null`. Review [the distribution trust policy](../SECURITY.md#browser-and-extension-updates) first. Signed installers require a valid signature and independently approved certificate SHA-256 in `signerSha256`.

To migrate `installOnLaunch` settings, run `.\src\Setup.ps1 -Install` from [trusted source](releases.md#initial-setup-verification). Setup saves `config.legacy.json`, switches to Manual and keeps the approved tag and hash. Prior unsigned-installer approvals, signer pins, patch-gap approvals and MV2 test results expire. Check the new trust settings (unsigned installers are blocked by default), run `-Stage -TestCompatibility` and select Automatic if desired.

Setup can record the installed release without running the installer if the old approval, signing policy, successful install log, official release data, Windows registration and file hashes (including `setup.exe`) agree. Keep the old log and configuration until migration succeeds.

The updater compares Chromium versions, then numeric packaging revisions. If the installed revision is unknown (e.g. after repair), it waits for a newer Chromium version. A changed download for the recorded tag or an older release requires manual attention.

## Start menu shortcut and taskbar pin

Setup and successful self-update maintain the **Chromium Updater** Start menu entry. Windows pinning/unpinning is manual. Chromium retains its own window identity and existing pin.

Run installed `app\Setup.ps1 -Integrate` to redirect existing Desktop and Start menu Chromium shortcuts to the updater. Setup backs up the originals and preserves arguments, icons and working directories. This command also repairs the updater shortcut or refreshes its icon after changing `browserPath`. Check any reported edited or unowned shortcut before retrying. Direct launches, the original taskbar pin and file/URL associations remain unchanged.

On uninstall, Setup removes its own unchanged shortcut and restores unchanged integrated Chromium shortcuts. If a shortcut was edited, check its backup in `shortcut-backups` before restoring it manually. See the [README](../README.md#uninstall-or-get-help) for normal uninstall/reinstall.

## Advanced commands

Use PowerShell 7.5 or newer. From [trusted source](releases.md#initial-setup-verification), `.\src\Setup.ps1 -Install` installs or repairs the updater (not guided browser setup). Existing installations predating self-update need this once. Verify release packages first using the [release procedure](releases.md#verify-and-reinstall).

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
- `-Apply -NoLaunch` applies an update that passes verification and any required approval without launching Chromium; `-RetryExtensionUpdates` requires a normal browser launch. Advanced uninstall: installed `app\Setup.ps1 -Uninstall` or `.\src\Setup.ps1 -Uninstall` from trusted source.
- For quiet shortcut use, pass URLs and browser arguments directly to `app\ChromiumUpdater.exe`. From PowerShell, e.g. `& $update -Force -BrowserArguments @('--profile-directory=Default','https://example.com/')`.

Normal maintenance exit codes: 0 completed, 1 failed, 2 action required or deferred. See backup-specific codes below.

## Backup verification

Before updating, the updater copies the full Application and User Data trees using Robocopy and compares paths/file metadata. It also hashes the closed source before copying and checks both source and backup against that record. Copy, hash or read errors, missing/changed files in scope or an observed browser restart block installation.

SHA-256 content checks (`sha256-v1`) cover:

- Every Application file, including the browser, installer and assets.
- User Data's `Local State`; each top-level profile's `Preferences`, `Secure Preferences`, `Bookmarks`, `Bookmarks.bak`, `Current Session`, `Current Tabs`, `Last Session` and `Last Tabs`.
- `History`, `Login Data`, `Login Data For Account`, `Web Data`, `Account Web Data`, `Cookies` and `Network\Cookies` in each profile, including present SQLite journal, WAL and SHM files.
- Each profile's `Sessions`, `Extensions`, `Extension State`, `Extension Rules`, `Extension Scripts`, `Local Extension Settings`, `Sync Extension Settings` and `Managed Extension Settings` trees.

Other profile files (including IndexedDB, website storage and caches) are checked by metadata, not content hashes.

Allow space for one full `backups\incomplete` copy plus two retained completed backups. Verification must pass before completion; `complete.json` records version, time and hashes. Failed copying or cleanup preserves completed backups. Recovery markers prevent rotation. If cleanup fails, check for open files or redirected paths while idle; preserve completed backups and records.

## Manifest V2 compatibility

Installed MV2 extensions (even disabled) or unknown manifest versions require the test. An unreadable extension list blocks browser installation. Same-version packaging updates verify the installer contents even for MV3-only profiles.

Install [official 7-Zip](https://www.7-zip.org/download.html) in default Program Files (matching EXE/DLL, 26.06 or newer); allow at least 2 GiB free on the updater drive for extraction. Run `-Stage -TestCompatibility` to test the verified installer with the latest stable signed full uBlock Origin CRX in a disposable profile.

- **Pass:** installation may proceed if other checks pass. Reused only for the exact installer, CRX and test version.
- **Incompatible:** background initialization or filtering failed.
- **Inconclusive:** supported payload or MV2 result could not be established.
- **Operational failure:** verification, resource, timeout or cleanup error.

The test loads unpacked full uBlock Origin to check blocked and allowed requests, not signed installation or other MV2 extensions. After installation, the updater checks browser files and compares each profile's uBlock Origin ID, version and manifest with the tested package. Older, legacy or unverifiable copies do not count as a match. Pending extensions do not block an otherwise valid browser security update. Normal checks use the latest stable extension release; first-run verification may check a specific installed version.

If the test fails, fix the reported problem and retry. If `mv2-work` remains, close the isolated Chromium, confirm test processes have exited and remove the folder while idle. There is no override. Switch to Manual to pause automatic installation. Before updating outside the updater, test the exact installer and extensions in disposable Windows, verify its hash and applicable signature, close Chromium and back up Application and User Data. Verify the installed version and profiles; the packaging revision may be unknown.

## Updater maintenance and recovery

Resume first-time setup using the same trusted download if no browser recovery marker exists. After completed uninstall, reinstall using the same or a newer Setup with saved settings. If Setup reports incomplete uninstall, leftover updater files or browser recovery, keep `updater-uninstalled.json` and follow recovery instructions.

Failed updater downloads or verification leave the current version active. Replacement errors restore it, but a hard interruption can leave `app` missing, the old version in `updater-previous-app` and the new one in `updater-work\next-app`.

For damaged, ambiguous or interrupted updater installs:

1. Wait for updater operations to finish. Keep the updater folder, especially the previous version, configuration, `updater-uninstalled.json`, `onboarding.json` and recovery records.
2. Run `Setup.ps1 -Install` from [trusted source](releases.md#initial-setup-verification) or the [signed package](releases.md#verify-and-reinstall). This restores the launcher at its original path and the updater scripts. Prefer the same or newer version; downgrading may restore an old public signing key. If it fails, keep the files and seek help.
3. If `installation.json` remains, follow browser recovery before launching. Recheck the updater shortcut and settings; pause self-updates with `selfUpdateEnabled` if investigating a release.

## Recover an interrupted installation

Keep Chromium closed and verify the installer/setup processes have exited. The updater blocks its own browser starts while `installation.json` exists.

**First installation:** a marker with `Fresh: true` has no prior browser backup. Reopen Setup from the same trusted download. It checks the exact release, Windows registration and installed files before saving the marker as `installation-recovered-*.json`. If verification fails, keep the marker, browser files and user data. Check the installer and log, repair the exact recorded release and reopen Setup without deleting the marker.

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
| `downloads`, `extension-packages` | Downloaded browser and extension packages |
| `backups`, `installation.json` | Completed/incomplete backups and installer recovery marker |
| `shortcut-backups`, `updater-shortcut.json` | Original shortcuts and ownership record |
