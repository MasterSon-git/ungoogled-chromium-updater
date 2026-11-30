# Ungoogled Chromium Updater

Keep Ungoogled Chromium and its extensions up to date on Windows. This is an independent, unofficial project.

- Installs browser updates when Chromium is closed and verifies backups before installation.
- Tests Manifest V2 compatibility when needed, using full uBlock Origin.
- Checks extensions and opens verified updates for confirmation in Chromium.
- Reports the version gap to Chrome Stable and updates itself using signed releases.

No background service or scheduled task is required.

## Requirements

- Windows 10 or newer (x64, ARM64 or x86), using a regular Windows account.
- A standard per-user Chromium installation under `%LOCALAPPDATA%\Chromium`, or no Chromium installation yet.
- Microsoft PowerShell 7.5+ and official 7-Zip 26.06+ in Program Files. Setup can open their download pages.

## Download and install

Open the [Releases page](https://github.com/MasterSon-git/ungoogled-chromium-updater/releases). For a new installation, download **Source code (zip)** from a release that includes `Setup.cmd`. If none is available, wait for a release with guided setup. Prereleases are for testing.

Already installed the updater? Just keep using Chromium Updater. The separate `ungoogled-chromium-updater-v1.zip` and `.sig` files are for automatic updater updates and [manual recovery](docs/releases.md#verify-and-reinstall).

The source ZIP is not covered by the updater's signature. Before running it, verify the download using information from a separate trusted source (or obtain the source files through that channel). See [download verification](docs/releases.md#initial-setup-verification). Do not unblock or run code you cannot verify.

1. Right-click the verified ZIP in File Explorer, select **Properties**, then **Unblock** and **Apply** if offered. Select **Extract All**.
2. Open the extracted folder and double-click **Setup.cmd** (not as administrator). Install any requested prerequisites and reopen Setup.
3. Follow the prompts to install Chromium or check your existing installation. Confirm the browser update trust policy if you accept it. Choose whether to install full uBlock Origin and Chromium Web Store by NeverDecaf. If Setup asks to allow PowerShell scripts for the updater, read the prompt and approve only if you agree. System and administrator policies are not changed.
4. Open **Chromium Updater** from Start and confirm any extension prompts in Chromium.

## Everyday use

Open **Chromium Updater** instead of Chromium. Pin it to the taskbar from Start if you like. Your original Chromium shortcut still opens the browser directly, without update checks.

The updater shows a console when a check is due and opens Chromium afterwards. Once the daily check is complete, later launches are quiet. Close Chromium yourself if asked.

If asked, enable **Always prompt for install** in Chromium and reopen the updater. Hold **Shift** while opening the updater to retry a dismissed extension prompt with **R**, or cancel a first-run recommendation using its displayed number. [Extension instructions](docs/extensions.md)

The updater cannot silently approve extensions. The MV2 test covers only the tested browser and full uBlock Origin version. Browser installers may be unsigned; a checksum from the download site does not independently authenticate the publisher. [Security and limitations](SECURITY.md)

## Uninstall or get help

Open **Setup.cmd** from the original verified download, type **U**, confirm and unpin Chromium Updater yourself. Chromium, profiles, settings and backups remain. To reinstall, use Setup from the same or a newer version, following the download verification instructions.

For troubleshooting, advanced settings, manual updates or recovery, see [maintenance](docs/maintenance.md). Report bugs via [GitHub Issues](https://github.com/MasterSon-git/ungoogled-chromium-updater/issues) and vulnerabilities [privately](SECURITY.md#report-a-security-problem).

## License

Original code, scripts, tooling and documentation: [Zero-Clause BSD (0BSD)](LICENSE). Original creative assets, if added: [CC0 1.0 Universal (CC0-1.0)](https://creativecommons.org/publicdomain/zero/1.0/). [Third-party notices](THIRD_PARTY_NOTICES.md) | [Development](CONTRIBUTING.md) | [Release procedures](docs/releases.md)
