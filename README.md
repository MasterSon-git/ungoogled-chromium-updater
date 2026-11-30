# Ungoogled Chromium Updater

Keep Ungoogled Chromium and its extensions up to date on Windows. This is an independent, unofficial project.

- Installs official stable browser updates when Chromium is closed, with verified backups.
- Checks whether browser updates work with full uBlock Origin (Manifest V2).
- Checks approved extensions and opens updates for confirmation in Chromium.
- Warns when Chromium is behind Chrome Stable and updates itself automatically using signed releases.

No background service or scheduled task is required.

## Requirements

- Windows 10 or newer (x64, ARM64 or x86), using a regular Windows account.
- A standard Chromium installation for your Windows account, or no Chromium installation yet.
- Microsoft PowerShell 7.5+ and official 7-Zip 26.06+ in Program Files. Setup can open their download pages.

## Download and install

Download **Source code (zip)** from the [latest release](https://github.com/MasterSon-git/ungoogled-chromium-updater/releases/latest).

1. Right-click the ZIP in File Explorer, select **Properties**, then **Unblock** and **Apply** if offered. Select **Extract All**.
2. Double-click **Setup.cmd** in the extracted folder (not as administrator).
3. Follow the on-screen instructions.
4. Open **Chromium Updater** from the Windows Start menu and confirm any extension prompts in Chromium.

Only download the updater from this project's GitHub repository. You trust that repository for the first installation. Browser installers may be unsigned. See [security and limitations](SECURITY.md).

Already using Chromium Updater? Keep launching it normally to receive automatic updates. [Upgrading an older installation without self-updates](docs/maintenance.md#updater-maintenance-and-recovery).

## Everyday use

Open **Chromium Updater** instead of Chromium. Pin it to the taskbar from Start if you like. The original Chromium taskbar pin opens the browser directly, without update checks.

The updater shows a console when checking for updates and opens Chromium afterwards. Once the daily check is complete, later launches are quiet. Close Chromium yourself if asked.

Confirm extension updates in Chromium when prompted. If a prompt is missing or you dismissed it, see the [extension instructions](docs/extensions.md).

## Uninstall or get help

Open **Setup.cmd** from the [latest release](https://github.com/MasterSon-git/ungoogled-chromium-updater/releases/latest), type **U**, confirm and unpin Chromium Updater. Chromium, profiles, settings and recovery data remain. Use Setup from the same or a newer version to reinstall.

For troubleshooting, advanced settings, manual updates or recovery, see [maintenance](docs/maintenance.md). Report bugs via [GitHub Issues](https://github.com/MasterSon-git/ungoogled-chromium-updater/issues). Report security problems [privately](SECURITY.md#report-a-security-problem).

## Development

This project was developed entirely using AI coding agents under human direction. Requirements, design decisions, testing and release approvals are overseen by the maintainer.

## License

Original code, scripts, tooling and documentation: [Zero-Clause BSD (0BSD)](LICENSE). Original creative assets, if added: [CC0 1.0 Universal (CC0-1.0)](https://creativecommons.org/publicdomain/zero/1.0/). [Third-party notices](THIRD_PARTY_NOTICES.md) | [Development](CONTRIBUTING.md) | [Release procedures](docs/releases.md)
