# Contributing

Thanks for taking a look. This project targets **Windows PowerShell 5.1**, so
please do not use PowerShell 7-only syntax.

## Before submitting a PR

1. Run the syntax/privacy check:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Syntax.ps1
   ```
2. Run the core tests:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Core.ps1
   ```
3. Run a diagnostic against your machine:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\claude-guard.ps1 -Diagnose
   ```
4. Do not commit `config.ini`, `state.ini`, screenshots containing your IP or
   username, or any real proxy/account credentials.

## Code style

- Keep files ASCII for `.bat`, UTF-8 with BOM for `.ps1`/`.psm1`.
- Prefer small functions and explicit error handling over `Write-Host`-driven
  control flow.
- Network and firewall checks belong in `lib/ClaudeGuard.Core.psm1`; UI code
  belongs in `claude-guard.ps1`.
- Do not add telemetry, network uploads, or automatic configuration changes.

## Reporting bugs

Include:

- Windows version and PowerShell version;
- output of `Diagnose.bat`;
- whether Clash/TUN is in use and which proxy product;
- the failing check and any error text.

Redact your public IP, username, and local paths before posting.
