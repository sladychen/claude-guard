# Security Policy

## Scope

Claude Guard reads local process, TCP connection, adapter, Windows Firewall and
current-user proxy settings. It does not read Claude credentials or conversation
content and does not upload telemetry.

The optional firewall installer creates outbound block rules for `claude.exe`.
Review `scripts/Install-Firewall.ps1` before running it with administrator
rights.

## Reporting a vulnerability

Please use GitHub's **Security → Report a vulnerability** flow on the repository
instead of opening a public issue. Include:

- affected version;
- reproduction steps;
- impact;
- whether administrator rights are required.

Please do not include real IP addresses, usernames, tokens, or account data in
the report.
