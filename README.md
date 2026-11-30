# Ungoogled Chromium Updater

Keep Ungoogled Chromium on Windows up to date without manually downloading each browser release. This independent, unofficial project is not affiliated with Chromium, ungoogled-chromium, uBlock Origin or other upstream publishers.

- Installs eligible stable browser updates when Chromium is closed, with verified backups and an MV2 compatibility check when needed.
- Checks approved extensions, including full uBlock Origin, and opens verified updates for confirmation in Chromium.
- Reports the version gap to Chrome Stable and updates the updater itself from signed releases.

## Before you start

Use a supported Windows 10 or newer installation (x64, ARM64 or x86), a regular Windows account and the standard per-user Chromium layout under `%LOCALAPPDATA%\Chromium`. Guided Setup requires Microsoft PowerShell 7.5 or newer and official 7-Zip 26.06 or newer in Program Files. Setup can direct you to their download pages.

## Download and install

Open the [project releases](https://github.com/MasterSon-git/ungoogled-chromium-updater/releases).

- **New installation:** choose a maintainer-reviewed release whose tagged source includes `Setup.cmd` and download **Source code (zip)**. Guided setup first exists in the 0.1.1-rc.4 source; earlier published prereleases do not include it. If no suitable release is published, wait for an authorized release. Prereleases are for testing, not stable releases.
- **Already using the updater:** normally keep using Chromium Updater. Stable updater releases install by default; prereleases require opting in to Staging. The separately named `ungoogled-chromium-updater-v1.zip` and `.sig` are for signed self-updates and [advanced manual installation](docs/releases.md#verify-and-reinstall), not guided Setup.

The source ZIP is your initial trust decision: the separate updater signature does **not** authenticate it. Obtain the exact reviewed tag and public signing pin independently of the download. Compare the ZIP with a trusted SHA-256, or obtain the reviewed source through a trusted maintainer channel. See [verification instructions](docs/releases.md#initial-setup-from-a-reviewed-source-archive). Do not run or unblock unverified code.

1. In File Explorer, right-click the verified ZIP, select **Properties**, then **Unblock** and **Apply** if offered. Select **Extract All** to a local folder.
2. Double-click **Setup.cmd** (not as administrator). Install any requested prerequisites and reopen Setup.
3. Choose a new browser or verify your existing per-user installation. Review the browser publisher trust policy and optionally select full uBlock Origin and Chromium Web Store by NeverDecaf. If offered, approve process-only RemoteSigned for this updater; configured administrator policies still apply.
4. Open **Chromium Updater** from Start and confirm any extensions in Chromium.

## Everyday use

Open **Chromium Updater** instead of Chromium. Right-click its Start menu entry to pin it to the taskbar. The first due check each day displays a console; subsequent completed checks are quiet. Close Chromium manually when an update needs exclusive access.

If asked, enable **Always prompt for install** in Chromium and relaunch via the updater. Hold **Shift** while opening Chromium Updater and choose **R** to retry a dismissed extension prompt. [Extension instructions](docs/extensions.md)

The updater cannot coordinate direct Chromium launches or silently approve extensions. The MV2 test covers a specific full uBlock Origin combination, not every extension. Browser installers may be unsigned; hosted checksums alone cannot authenticate the publisher. [Security and limitations](SECURITY.md)

## Uninstall or get help

Reopen reviewed **Setup.cmd**, type **U**, confirm and unpin Chromium Updater yourself. Chromium, profiles, settings and recovery data remain. Reopen reviewed Setup of the same or a newer version to reinstall after completed removal.

For problems, advanced settings, manual updates or interrupted installations, see [maintenance and recovery](docs/maintenance.md). Report non-sensitive problems via [GitHub Issues](https://github.com/MasterSon-git/ungoogled-chromium-updater/issues). For security reporting see [Security](SECURITY.md#report-a-security-problem).

## License

Original code, scripts, tooling and documentation: [Zero-Clause BSD (0BSD)](LICENSE). Original creative assets, if added: [CC0 1.0 Universal (CC0-1.0)](https://creativecommons.org/publicdomain/zero/1.0/). [Third-party notices](THIRD_PARTY_NOTICES.md) | [Development](CONTRIBUTING.md) | [Release procedures](docs/releases.md)
