# Extension maintenance

## Install a verified update

Use this procedure for both first-run recommendations and later updates.

1. Open **Chromium Updater**. If it asks for a setting change, open `chrome://flags/#extension-mime-request-handling` in Chromium, select **Always prompt for install** and relaunch through the updater. Pending requests resume on the next regular launch, even before the daily check is due.
2. Review the profile, extension and permission changes shown by the updater. Confirm the native Chromium prompts separately, including overlapping prompts for multiple extensions. Keep disabled extensions disabled.
3. A request is not a completed installation. The updater checks the installed registration and signed manifest on a subsequent check. If activation is delayed, restart Chromium and reopen the updater. A dismissed or declined prompt stays pending without automatic duplicate requests.
4. To retry, hold **Shift** while opening **Chromium Updater**, type **R** and press Enter. Press Enter alone for a normal launch. For manual fallback, open the listed staged CRX as a local file URL in the named profile, or use signed drag-and-drop on `chrome://extensions` if needed. Use one workflow per candidate. [Upstream installation FAQ](https://github.com/ungoogled-software/ungoogled-chromium-wiki/blob/master/faq.md)

Automatic handoff requires a regular, responsive Chromium window in the configured user-data directory. Private, app, headless and alternate user-data launches retain their normal behavior. Failed handoffs retain the verified CRX. See [advanced commands](maintenance.md#advanced-commands) for staging, verification and explicit retry.

### First-run recommendations

Setup independently offers full uBlock Origin and Chromium Web Store by NeverDecaf for the selected profile. Full uBlock Origin requires a matching compatibility pass; if it fails, pause setup or continue without it. Use the procedure above. To permanently cancel a pending recommendation, use its displayed number in the Shift console. This does not close Chromium prompts or uninstall anything. Completed/canceled recommendations are not reopened on later removal. If the browser changes before enrollment, retry can test the current verified combination.

## Approved sources and permissions

The updater inventories all readable profiles, including disabled entries, and services built-in components with the browser. New registrations are picked up after installation/startup or on later checks. It checks full uBlock Origin and Chromium Web Store on their official GitHub channels; other Store extensions require explicit approval.

To approve an additional Store extension, verify its official listing, developer and exact ID, then add that ID with value `"ChromeWebStore"` under `extensions` in the private `config.json` (see [configuration](maintenance.md#configuration)). Unknown sources are reported, not silently enrolled. The [security policy](../SECURITY.md#browser-and-extension-updates) describes signature and permission checks and their limits.

Review permission changes in Chromium, especially scope and restriction changes. Do not accept changes simply because an artifact is signed. If you knowingly approve an already-installed permission change, while idle back up `state.json` and remove only that extension's baseline entry; run `-CheckOnly -VerifyCurrent`. See the [command reference](maintenance.md#advanced-commands).

Verified staged packages are kept in `extension-packages` under the private updater directory. The cache is capped at 256 MiB; managed files older than seven days are pruned on staging writes. If full, remove unneeded CRXs while idle.

## Chrome Web Store

Keep [Chromium Web Store](https://github.com/NeverDecaf/chromium-web-store) available for installing from the Store. Its badge checks and user-initiated downloads are separate from the updater and may offer a different version. Review its permissions and any additional sources yourself. Userscript and filter-list updates are managed by their own extensions.

Ungoogled Chromium disables the native extension manifest fetch queue; the built-in Update button does not provide unattended CRX installation. The helper has no supported exact-CRX handoff interface. The updater does not use enterprise force-install policies, which can grant permissions and prevent disabling extensions. [Upstream patch](https://github.com/ungoogled-software/ungoogled-chromium/blob/f45ef24307dce0fb5a53e4db4d7e35cdf159745f/patches/core/ungoogled-chromium/disable-webstore-urls.patch) | [Force-install policy](https://chromium.googlesource.com/chromium/src/+/HEAD/components/policy/resources/templates/policy_definitions/Extensions/ExtensionInstallForcelist.yaml)

## Full uBlock Origin

The signed full GitHub extension (`fkgkibajhfbepljeaefdnfnegdcjomkh`) differs in identity from the legacy Store version (`cjpalhdlnbpafiamejdnhcphjbkeiagm`). The latter needs manual migration, not an in-place update. [Official stable releases](https://github.com/gorhill/uBlock/releases/latest) | [Update manifest](https://github.com/gorhill/uBlock/blob/master/dist/chromium/update.xml)

1. In the legacy dashboard, use Settings > **Back up to file**. Save My filters, My rules and Trusted sites separately if used. Record enabled state and custom site, file and incognito grants. [Publisher instructions](https://github.com/gorhill/uBlock/wiki/Dashboard%3A-Settings)
2. Back up the closed profile and validate the intended browser build. Obtain and verify the signed Chromium CRX from the official stable GitHub release. Install using the native procedure above. Keep the old copy until the replacement works.
3. Restore the JSON in the new dashboard; check filters, dynamic rules, trusted sites, imported lists and settings. Deliberately restore needed browser-side grants. Temporarily disable the old copy during comparison and restore the original enabled state after testing.
4. Use the [logger](https://github.com/gorhill/uBlock/wiki/The-logger) to test a safe request that should be blocked and confirm it succeeds with filtering paused for that site; restore filtering. Verify new ID and version in `chrome://extensions` and run the signed channel check. Remove the old copy only after successful validation and explicit user approval.

The [MV2 gate](maintenance.md#manifest-v2-compatibility) reports whether each profile matches the tested full uBlock Origin combination. It does not validate all installed MV2 extensions.
