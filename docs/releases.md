# Updater release procedure

Use [SemVer](https://semver.org/) in `src/Updater.version` and matching `vMAJOR.MINOR.PATCH[-rc.N]` tags. Increment each prerelease identifier; build metadata is reserved. Publish the final version under its own stable tag. On every bump, match the literal informational/product version in `src/Launcher.cs` and file version `MAJOR.MINOR.PATCH.0`. Stable accepts stable tags; Staging also accepts prereleases. Clients select the highest eligible version above the installed version from the latest 100 releases.

## Repository settings

Before approving any release, verify:

- `main` requires pull requests and **Windows validation**; independently review the exact commit, release tooling and pinned action SHAs.
- Active `v*` tag rules restrict creation to the authorized maintainer (narrow bypass), with separate update/delete restrictions and no routine bypass. Default Actions token is read-only.
- `release-signing` environment requires maintainer review, no administrator bypass, and selected tag rule `v*` without branch deployment rules. For this single-maintainer repository, Prevent self-review is off. `UPDATER_SIGNING_KEY` exists only as an Environment Secret. Verify the approval gate; if unavailable for the plan/visibility, obtain the required plan or separately approved visibility before provisioning. [Environment settings](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
- Immutable releases are enabled. The publish job and client check immutable status; the client's signed SemVer tag must match the editable GitHub prerelease flag. [Immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)

Anonymous delivery requires a public repository and published releases. Tags, signing, publication, visibility and production activation require maintainer authorization.

## Initial setup verification

For guided installation, download **Source code (zip)** from a published release containing `Setup.cmd`, not the development branch or the v1 update package. The updater package signature does **not** authenticate GitHub's source ZIP.

For a new installation, the project's GitHub repository is the initial trust source. Use the linked Releases page, not an unofficial mirror. Subsequent self-updates must pass signature verification using the installed public key.

For additional assurance, if you have the release tag, commit, public key fingerprint or ZIP checksum from an independent trusted channel, compare the download with that information. In PowerShell, use `Get-FileHash -Algorithm SHA256 -LiteralPath $sourceZip` to compare an independently supplied ZIP checksum. A checksum or key downloaded from the same repository cannot independently authenticate the initial download. If an independent comparison fails, do not install.

For optional independent verification of a Git checkout, compare `git rev-parse HEAD` and the tag's resolved commit to the trusted full commit SHA; ensure the working tree is unmodified. To compare the public pin fingerprint, read the PEM assigned to `UpdaterReleasePublicKey` in `src/ReleaseTrust.ps1` as data (do not execute untrusted scripts), import into a trusted PowerShell/.NET RSA instance with `ImportFromPem` and hash `ExportSubjectPublicKeyInfo()` with SHA-256. Compare the DER fingerprint with the independent record.

If you trust the download, unblock the ZIP in File Explorer (**Properties > Unblock > Apply**) if needed, extract to a new local folder and open Setup normally. Setup checks PowerShell and downloaded script marks. Process-only RemoteSigned consent does not bypass configured signing policies. [Execution policy](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies)

## Bootstrap signing and key rotation

Provision a new key only with separate maintainer approval.

1. Generate RSA 3072 or 4096 on a trusted Windows workstation using `RSA.Create(3072)` or `RSA.Create(4096)`. Export public SPKI PEM (`ExportSubjectPublicKeyInfoPem()`) and record SHA-256 of DER (`ExportSubjectPublicKeyInfo()`) through a trusted administrative channel.
2. Review a PR adding only the public PEM in `src/ReleaseTrust.ps1`. Independently compare its fingerprint and verify a local signing challenge.
3. After checking environment protection, import base64 of the unencrypted PKCS#8 private DER into the environment secret. Disable transcription/tracing; never write private bytes to disk or pass them in arguments. Example with the newly created `$rsa`:

   ```powershell
   $privateBytes = $rsa.ExportPkcs8PrivateKey()
   try {
       [Convert]::ToBase64String($privateBytes) |
           gh secret set UPDATER_SIGNING_KEY --env release-signing --repo MasterSon-git/ungoogled-chromium-updater
       if ($LASTEXITCODE) { throw 'Could not import the environment signing key.' }
   } finally {
       [Array]::Clear($privateBytes)
       $rsa.Dispose()
   }
   ```

4. If retaining a key backup, use approved encrypted private storage and separate recovery credentials; test decryption and fingerprint comparison. GitHub Secrets cannot be retrieved as backups.

For planned rotation, release a higher bridge version with the new `UpdaterReleasePublicKey` and old `UpdaterBridgeSigningPublicKey`, signed using the old secret. The bridge pin is for CI verification; existing clients trust their installed key. Publish eligible Stable/Staging bridges as needed, then change the secret and clear the bridge pin in the next reviewed release. Clients missing the bridge need a verified bridge or trusted manual bootstrap. For key loss or compromise, suspend signing/publication, notify affected users via a trusted channel and provide a trusted manual installation with the replacement public key. [Threat model](../SECURITY.md#updater-self-update)

## Build, approve and publish

1. Select the independently reviewed commit reachable from `origin/main`, with passing Windows CI and intended version/channel. Optionally build unsigned locally:

   ```powershell
   git fetch origin main
   .\tools\Release.ps1 -Commit $reviewedCommit -OutputDirectory $outputDirectory
   ```

2. With authorization, create an annotated matching tag and push only that tag. Use English release notes from the annotation. Identify source ZIP versus signed update assets, whether guided Setup is present and the intended channel; provide verification guidance and link to [installation](../README.md#download-and-install).

   ```powershell
   git tag -a $releaseTag $reviewedCommit
   git push origin "refs/tags/$releaseTag"
   ```

3. In the tag workflow, verify the reviewed commit, passing Windows checks, matching reproducible unsigned builds, ZIP contents and SHA-256 before approving **Sign approved release**. Cancel on any mismatch. The read-only signing job verifies the artifact by ID/hash and produces only the detached signature.
4. The separate publication job (contents write, no key) rechecks ZIP hash/signature, derives prerelease status from the version and publishes both assets via a draft. It uses tag notes via `--notes-file`, explicit `--repo` and `--verify-tag`. If publication fails inspect the draft and tag before retrying. [CLI reference](https://cli.github.com/manual/gh_release_create)
5. Verify the immutable release, anonymous API and both asset downloads. With approval, test live delivery in an isolated Windows installation: `.\src\Setup.ps1 -Install -TestInstall ([guid]::NewGuid())`, test-only browser/argument recorder and disposable profile, approved bootstrap pin, `updaterChannel: "Staging"` and `selfUpdateEnabled: true`. Start its `app\ChromiumUpdater.exe`. Validate delivery between approved test versions, including upgrade from the previous test installation. Record hashes, version, launch arguments, shortcut and recovery results in PRs or release notes before Stable approval. Never use production as a test.

## Package compatibility

The builder uses Git objects, fixed ZIP ordering/timestamps and selected flat payload files (scripts, C# source, sample configuration, notices and manifest). The reproducibility claim is for the ZIP, not the locally compiled launcher. The v1 signature is RSA PKCS#1 v1.5 with SHA-256 over five ASCII lines (each LF-terminated): `Ungoogled Chromium Updater package v1`, `MasterSon-git/ungoogled-chromium-updater`, tag, decimal ZIP byte count and lowercase ZIP SHA-256.

Keep the v1 core files and entry-point contracts while older clients depend on them; additional bounded, named scripts/C#/JSON/Markdown/text are permitted. Older clients compile `Launcher.cs` as a single file. For format changes first release a v1 bridge accepting both formats, test it on an older client and preserve a trusted manual upgrade path.

## Verify and reinstall

For advanced manual installation/recovery, use a trusted checkout with the expected public key, PowerShell 7.5+, and the exact `ungoogled-chromium-updater-v1.zip` and matching `.sig` side by side. Set `$packagePath`, `$version` (without the leading v) and `$newLocalDirectory` to the downloaded package, intended exact version and new local extraction directory respectively.

```powershell
.\tools\Release.ps1 -VerifyPackage $packagePath -Version $version
```

Proceed only after successful signature, manifest and worker-probe verification. Let existing updater operations finish, then:

```powershell
Expand-Archive -LiteralPath $packagePath -DestinationPath $newLocalDirectory
& (Join-Path $newLocalDirectory 'Setup.ps1') -Install
```

The launcher target stays fixed. This is updater-only installation, not guided browser onboarding. See [updater and browser recovery](maintenance.md#updater-maintenance-and-recovery).
