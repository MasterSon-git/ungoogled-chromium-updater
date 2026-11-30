# Development

Read [working instructions](AGENTS.md) and [security](SECURITY.md). Use a dedicated branch and independent PR review. Update affected documentation with the change.

## Validate changes

On Windows with PowerShell 7.5 or newer, run from the repository root:

```powershell
.\tools\Test-Project.ps1
git diff --check
```

With [GitHub CLI](https://cli.github.com/) on PATH, run `.\tools\Test-Project.ps1 -ReleaseCli` to match Windows CI and the unsigned release build. This adds the publication argument/notes regression without publishing. The suite parses scripts and configuration and runs isolated execution-policy, browser/backup, onboarding/extension and self-update fixtures. Record local and CI results separately.

Use the smallest relevant test set for follow-up checks. Documentation-only changes need link, command and whitespace review, not unrelated live tests. Keep windows hidden, output captured and browser audio muted; request approval before a visible prompt. Do not use production profiles or keys.

## Focused Windows diagnostics

- To test installer compatibility, use an isolated updater installation and current [official 7-Zip](https://www.7-zip.org/download.html) in Program Files. Run `Update.ps1 -Stage -TestCompatibility` (see [command reference](docs/maintenance.md#advanced-commands)). Check the named artifacts, workspace cleanup and cached pass on repetition. Exit 2 can still accompany a Pass. Remove `mv2-pass.json` while idle for a fresh test; increment the test version in `src/Mv2.ps1` if the test or its verification criteria change.
- For a portable diagnostic, obtain the architecture-matched official browser ZIP and signed full uBlock Origin CRX and their expected hashes from the official release API. Run `.\tests\Runtime.ps1 -BrowserZip $zip -BrowserSha256 $zipHash -UboCrx $crx -UboSha256 $crxHash`. Use a disposable Windows environment: this diagnostic uses the default private runtime and a disposable profile. It does not establish installer equivalence.
- To test Chromium's extension prompts, use verified older/newer signed packages and disposable profiles with **Always prompt for install** enabled. Verify identity, stored data, disabled state and permissions after updating. To test how the updater opens prompts, accept one profile's prompt, decline another, check both versions, verify duplicate suppression and explicit Shift/R retry. Test permission-increase and Chrome Web Store and helper updates separately when relevant.
- For self-update, use a separate `Setup.ps1 -Install -TestInstall ([guid]::NewGuid())` installation and disposable browser/argument recorder. Verify version, argument forwarding, shortcut identity and applicable recovery behavior. Use fixture keys except for authorized live staging described in [release procedures](docs/releases.md).

## Contributions and privacy

By submitting original code, scripts, tooling or documentation, you agree to license it under [Zero-Clause BSD (0BSD)](LICENSE). Attribution for original contributions is optional. Dedicate original creative assets under [CC0 1.0 Universal (CC0-1.0)](https://creativecommons.org/publicdomain/zero/1.0/) and include its legal text with the first asset.

Verify third-party source and terms, preserve copyright/license text and record the source, affected files and terms in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Review exact staged and distribution contents for private data before committing. Keep environment-specific assessments private.
