# Security

## Report a security problem

Report suspected vulnerabilities privately through [Report a vulnerability](https://github.com/MasterSon-git/ungoogled-chromium-updater/security/advisories/new). Include the affected version, impact and reproduction steps. Redact credentials and private profile data.

Use [GitHub Issues](https://github.com/MasterSon-git/ungoogled-chromium-updater/issues) for non-sensitive bugs. Do not publish vulnerability details or private logs there.

## Trust boundaries and data

The updater uses HTTPS with Windows/.NET certificate validation, restricted hosts/initial paths and redirect destinations, byte limits and deadlines; cookies are disabled. Sources are the pinned official ungoogled-chromium Windows, uBlock Origin and Chromium Web Store GitHub repositories, this project's release feed, Google's Chrome Version History and Chrome Web Store update service. The Store query sends approved extension IDs and browser version. Logs are local.

The private local runtime (configuration, code, downloads, logs, state and backups) is restricted to the Windows user and SYSTEM. Processes running as that user, a compromised OS/runtime or modified trusted bootstrap are outside its protection. Managed paths avoid reparse points; use a local filesystem. Logs contain versions, extension/component IDs, verification counts and operational messages, not profile names or browser arguments. Backup paths and hashes stay in private completion records. Redact even local logs before sharing.

## Updater self-update

The initial installation must come from a trusted source because it contains the RSA public key used to verify future updater releases. GitHub's source ZIP is not authenticated by the detached signature on the separate updater package. Verify the source and key independently; see [initial setup verification](docs/releases.md#initial-setup-verification).

Setup verifies the Microsoft Authenticode signature and version of the PowerShell executable. It checks Windows download marks; unblock only after verifying the download. Process-only RemoteSigned is offered only for unconfigured Restricted policy (all scopes undefined), requires consent and is rechecked by the launcher. Existing PowerShell and administrator policies remain in force. The browser and installer do not inherit this policy.

The client accepts only immutable releases from the fixed repository with matching SemVer tag/prerelease status, exact asset names, published byte counts and SHA-256. Before opening the ZIP it verifies the detached RSA signature using the installed SubjectPublicKeyInfo pin; the signature binds format, repository, tag, length and digest. A bounded manifest must match flat, allowed archive entries and core files; extraction rejects traversal, links, reserved/colliding names and oversized content. The staged worker is probed, including CRX verifier compilation, and the launcher is compiled locally.

The signature authenticates packages, not availability or freshness. A hosting-only attacker can withhold, reorder or replay valid higher versions; strictly increasing installed versions prevent ordinary rollback. GitHub also hosts the protected signing environment: compromise of the account, protection settings, approved workflow or executing dependency can permit malicious signing. The [release procedure](docs/releases.md) defines separate build/sign/publish permissions, independent pin review, approval, key rotation and trusted manual recovery.

Self-update is verified and staged under the lock; activation waits for initiating processes to exit, reacquires the lock and checks the planned version transition. The previous updater is retained; an interruption during replacement may require manual recovery. An unresolved browser installation blocks the updater from launching Chromium. Shortcut ownership binds path and content hash; edited/unowned shortcuts are not silently replaced or removed. Guided reinstall checks completed uninstall evidence, clean layout, retained settings and same-or-newer version; it tests the new worker before reinstalling. See [recovery](docs/maintenance.md#updater-maintenance-and-recovery).

## Browser and extension updates

Both Automatic and Manual browser modes pin the official distribution repository and asset path, verify byte count, SHA-256, executable version, architecture and Authenticode. The example policy allows unsigned Windows installers. Hosted checksums prove equality with hosted metadata, not independent publisher identity; compromise of the upstream account or build pipeline remains a risk. Signed installers require valid Authenticode and the configured signer certificate SHA-256. An unsigned installer cannot satisfy a signer pin. Manual approval adds exact tag/hash consent, not weaker verification.

Setup asks for consent to the browser update trust policy, checks for existing per-user and machine-wide installations, and requires unused installation paths for fresh installs. It compares all files from the official installer (including embedded setup) with the installed browser before recording the release. The installer remains responsible for file and registration changes. The per-user update lock cannot exclude direct browser launches or external installers. A pending recovery marker blocks launcher starts. [Backup scope and recovery](docs/maintenance.md#backup-verification) describes full-tree metadata checks and the narrower content hash scope; these rely on the local filesystem and private records.

CRX publisher identity is anchored to the developer signature and exact extension ID; Store CRXs also require Chromium's pinned Google production proof. Approved update URL, version, byte count and published digest are checked, including cached bytes. Staged files are verified and atomically replaced. Before opening a CRX in Chromium, the updater rereads registration and checks the file hash again. It checks the configured browser instance, profile scope and MIME handling without modifying Chromium's flags, permissions, policies or integrity controls.

Opening an extension prompt does not confirm installation. Later checks compare the registered ID, source, version and selected manifest fields against the signed package and read the installed manifest when its standard relative path is available. First-run choices record the profile, package version and hash. If the registered version is the selected version, its package hash must also match. Canceling a recommendation closes only the updater request. Chromium controls installation and actual grants.

Permission review distinguishes required/optional API and host permissions and compares content-script rules as units (JS/CSS, matches, include/exclude filters, frames, execution world and timing). It flags changes/removal of selected restrictions such as CSP and external connections. Conservative comparison can flag narrowing; dynamic registrations, extension code, runtime grants and Chromium warning calculations are outside the audit. Review prompts in Chromium. [Native installation and retry](docs/extensions.md#install-a-verified-update)

## Compatibility test limitations

Official 7-Zip is checked in standard Program Files on a fixed local drive without reparse points. Matching EXE/DLL versions and official product/company metadata are required. Files must be unsigned or validly signed by Igor Pavlov; Setup asks users to confirm that unsigned files came from the official site. Descriptive metadata is not authentication: verify the official download and protect its installation directory.

Extraction enforces known full-payload layout and archive bounds; the installer does not execute during testing. The test verifies the latest stable full uBlock Origin CRX, loads its unpacked contents in an isolated muted profile with sandbox enabled and uses loopback/DevTools for initialization and request-filtering probes. Extraction and runtime are bounded; failed cleanup retains one workspace. A cached pass binds exact installer, CRX and test version. It does not prove signed native installation, permission behavior or compatibility with other MV2 extensions. [Gate outcomes](docs/maintenance.md#manifest-v2-compatibility)

Chrome Version History is an independent patch-gap comparison, not a determination of CVE applicability (source differences and backports matter).

See [license](README.md#license) and [third-party notices](THIRD_PARTY_NOTICES.md). The updater source distribution contains no third-party binaries.
