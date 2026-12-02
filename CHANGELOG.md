# Changelog

## v1.0.0 - 2026-12-02

First open-source release.

### Added

- `-Diagnose` console mode and `-Diagnose -Json` for bug reports.
- Configurable proxy host/port, TUN adapter, expected IP, IP service URL,
  refresh interval, Claude process name, firewall prefix, system proxy check,
  Clash config path, and expected Clash mode.
- Automatic firewall rule discovery by prefix.
- Audit of firewall rule program, direction, action, and remote address ranges.
- First-run `config.ini` creation from `config.example.ini`.
- Explicit baseline flow: an empty `ExpectedIP` is shown as "未设基准" instead
  of silently becoming "安全".
- Optional `AutoBaseline=1` for users who prefer automatic first-run baseline.
- Single-instance mutex.
- Window position persistence.
- Copy-diagnostics context menu action.
- Path-safe startup and firewall scripts, including paths containing spaces.
- Core unit tests, syntax/BOM/privacy checks, and GitHub Actions workflow.
- MIT license, README, security policy, contributing guide, and preview image.

### Changed

- Split check logic into `lib/ClaudeGuard.Core.psm1`.
- Replaced exact firewall rule names (`0`, `4`) with a configurable prefix.
- Improved error handling for missing config, invalid values, and offline IP
  service.
- Replaced Chinese-only launcher filenames with ASCII launchers, while keeping
  the UI and documentation in Chinese.

### Fixed

- Invalid `ProxyPort`, `RefreshSeconds`, `ExpectedIP`, and `IpServiceUrl` no
  longer crash or silently corrupt the check.
- Firewall check no longer treats a rule with an unverified remote range as
  fully safe.
- Startup and UAC elevation now handle paths containing spaces.
- The first-run flow no longer records an unverified IP as a safe baseline by
  default.
- TCP enumeration errors now surface as “检查失败 / 防护降级” instead of being
  mistaken for “0 个外部连接”.
