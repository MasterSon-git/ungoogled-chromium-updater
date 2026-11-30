# Extension maintenance

## Install a verified update

Use this procedure for both first-run recommendations and later updates.

1. Open **Chromium Updater**. If asked, open `chrome://flags/#extension-mime-request-handling` in Chromium, select **Always prompt for install** and relaunch through the updater. Waiting updates resume even before the daily check is due.
2. Check the profile, extension and permission changes shown by the updater. Confirm each prompt in Chromium separately. Keep disabled extensions disabled.
3. The next check verifies what Chromium actually installed. If the extension does not activate immediately, restart Chromium and reopen the updater. Dismissed or declined prompts are not opened again automatically.
4. To retry, hold **Shift** while opening **Chromium Updater**, type **R** and press Enter. Press Enter alone for a normal launch. If the prompt cannot be opened, use the downloaded CRX file shown in the console: open it as a local file URL in the named profile, or drag it onto `chrome://extensions`. Use only one method per extension. [Upstream installation FAQ](https://github.com/ungoogled-software/ungoogled-chromium-wiki/blob/master/faq.md)

The updater opens prompts only in a normal, responsive Chromium window using the configured user-data directory. Private, app, headless and launches with a different user-data directory are not used for automatic installation. If a prompt cannot be opened, the verified CRX remains available. See [advanced commands](maintenance.md#advanced-commands).

### First-run recommendations

Setup offers full uBlock Origin and Chromium Web Store by NeverDecaf separately for the selected profile. If the uBlock Origin compatibility test fails, stop Setup or continue without it. To permanently cancel a pending recommendation, hold **Shift** while opening the updater and choose its number. This does not close Chromium prompts or remove extensions. The updater will not offer canceled or previously installed recommendations again. If the browser changes before uBlock Origin is installed, retry can test the new combination.

## Approved sources and permissions

The updater checks extensions in all readable profiles, including disabled extensions. Built-in components are updated with the browser. Newly installed extensions appear on later checks. It checks full uBlock Origin and Chromium Web Store on their official GitHub channels; other Store extensions require explicit approval.

To approve an additional Store extension, verify its official listing, developer and exact ID, then add that ID with value `"ChromeWebStore"` under `extensions` in the private `config.json` (see [configuration](maintenance.md#configuration)). Extensions from unknown sources are reported, not updated automatically. The [security policy](../SECURITY.md#browser-and-extension-updates) describes signature and permission checks and their limits.

Review permission changes in Chromium, especially scope and restriction changes. A signed extension can still request new permissions. If you knowingly approve an already-installed permission change, back up `state.json` while the updater is idle, remove only that extension's saved permission record, and run `-CheckOnly -VerifyCurrent`. See the [command reference](maintenance.md#advanced-commands).

Downloaded CRXs are stored in `extension-packages` under the updater folder. The cache is limited to 256 MiB; files managed by the updater that are older than seven days are removed when saving new packages. If full, remove unneeded CRXs while the updater is idle.

## Chrome Web Store

Keep [Chromium Web Store](https://github.com/NeverDecaf/chromium-web-store) available for installing from the Store. Its badge and manual downloads work separately and may offer a different version. Check its permissions and sources yourself. Userscript and filter-list updates are managed by their own extensions.

Ungoogled Chromium disables automatic extension update requests. The built-in Update button cannot install these updates unattended, and Chromium Web Store has no supported interface for installing a specific verified CRX on request. The updater does not force-install extensions through enterprise policies, which can grant permissions and prevent disabling extensions. [Upstream patch](https://github.com/ungoogled-software/ungoogled-chromium/blob/f45ef24307dce0fb5a53e4db4d7e35cdf159745f/patches/core/ungoogled-chromium/disable-webstore-urls.patch) | [Force-install policy](https://chromium.googlesource.com/chromium/src/+/HEAD/components/policy/resources/templates/policy_definitions/Extensions/ExtensionInstallForcelist.yaml)

## Full uBlock Origin

The signed full GitHub extension (`fkgkibajhfbepljeaefdnfnegdcjomkh`) has a different extension ID from the legacy Store version (`cjpalhdlnbpafiamejdnhcphjbkeiagm`). The latter needs manual migration, not an in-place update. [Official stable releases](https://github.com/gorhill/uBlock/releases/latest) | [Update manifest](https://github.com/gorhill/uBlock/blob/master/dist/chromium/update.xml)

1. In the legacy dashboard, use Settings > **Back up to file**. Save My filters, My rules and Trusted sites separately if used. Record enabled state and custom site, file and incognito grants. [Publisher instructions](https://github.com/gorhill/uBlock/wiki/Dashboard%3A-Settings)
2. Close Chromium, back up the profile and check browser compatibility. Obtain the signed Chromium CRX from the official stable GitHub release and verify it. Install using the procedure above. Keep the old extension until the replacement works.
3. Restore the JSON in the new dashboard; check filters, dynamic rules, trusted sites, imported lists and settings. Restore any needed site, file and incognito permissions. Temporarily disable the old extension during comparison and restore the original enabled state after testing.
4. Use the [logger](https://github.com/gorhill/uBlock/wiki/The-logger) to test a safe request that should be blocked and confirm it succeeds with filtering paused for that site; restore filtering. Verify new ID and version in `chrome://extensions` and run `-CheckOnly -VerifyCurrent`. Remove the old extension only when you have confirmed the replacement works.

The [MV2 compatibility test](maintenance.md#manifest-v2-compatibility) reports whether each profile matches the tested full uBlock Origin combination. It does not validate all installed MV2 extensions.
