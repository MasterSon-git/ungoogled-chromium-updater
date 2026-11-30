# Working instructions

- Read the existing implementation and documentation first; verify upstream behavior against authoritative sources and released Windows binaries where needed.
- Preserve user data, identities, disabled states, native integrity and permission checks. Never weaken security for convenience. Keep changes focused and avoid unnecessary dependencies.
- Make routine end-user operations accessible without command-line knowledge; reserve PowerShell commands for advanced configuration, diagnostics and maintenance.
- Run relevant automated/static checks and focused isolated runtime validation when needed. Run local tests with hidden windows, captured output and no interactive prompts. Ask before a visible test. Verify isolated browser launches are muted (e.g. `--mute-audio`); skip and report any test whose silence cannot be established.
- Never terminate Chromium. Ask the user to close it manually for exclusive access and verify relevant processes have exited.
- Document security decisions and update affected documentation in the same change.
- Keep the README concise and user-first. Separate user, developer and security material; give each topic one authoritative location and link rather than duplicate. Use plain language in user instructions; reserve development jargon and review requirements for maintainer procedures. Describe actual checks, not vague assurances. Prefer actionable steps to prose. Describe current behavior, remove stale content and keep historical validation in issues, PRs or releases. Preserve security guarantees, recovery instructions and legal requirements.
- Never commit machine configuration, private extension inventories, credentials, logs, backups, browser data or downloads. Review the exact staged files for private material; keep publication assessments in private storage.
- License original code, scripts, tooling and documentation under 0BSD; use CC0-1.0 for original creative assets and include its legal text if added. Verify third-party provenance and terms, preserve notices and record them in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Follow [release procedures](docs/releases.md). Release tags, signing secrets, publication, public visibility changes and production self-update activation require maintainer approval.
- Test self-updates in a separate installation with test data, fixture-only keys and the approved public pin for authorized live staging. Leave production shortcuts, configuration and profiles untouched.
- Write in English and ASCII where practical. Report failures, unverified behavior and unresolved security concerns.
