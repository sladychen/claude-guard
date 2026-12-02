# Claude Guard

一个 Windows 桌面小挂件，用来观察 **Claude Code 是否绕过本地代理直连外网**，并检查代理链路、TUN、防火墙规则和系统代理是否仍然正常。

> **非官方项目。** Claude 是 Anthropic 的商标，本项目与 Anthropic 无关联。
> 本项目不提供代理、VPN、账号或区域解锁服务，只做本机网络状态检查。请遵守 Anthropic 服务条款和当地法律。

![界面示意](docs/preview.svg)

## 它解决什么问题

Claude Code 通常会读取 `HTTPS_PROXY` / `HTTP_PROXY`。但当代理挂掉、环境变量丢失或 TUN 异常时，它可能尝试直连。这个挂件会：

- 检查 Claude Code 进程有没有非本地 TCP 连接；
- 检查 Clash 核心、代理端口、TUN 网卡；
- 检查出口 IP 是否与基准一致；
- 检查 Windows 防火墙里是否还有“只允许本机代理”的规则；
- 检查系统代理和 Clash 的 `mode`。

默认**只读**。只有你主动运行 `Install-Firewall.bat` 时，才会创建 Windows 防火墙规则。

## 功能

- 半透明、无边框、置顶小挂件，可拖动
- 绿色 / 黄色 / 橙色 / 红色四类状态
- 悬停查看全部检查项和外部连接目标
- 右键立即检查、设置基准 IP、重新加载配置、打开配置、复制诊断信息
- 配置全部放在 `config.ini`，不写死个人路径或 IP
- 首次运行自动生成配置，不会自动把当前 IP 当成“安全基准”
- 单实例运行，避免重复打开多个挂件
- 自带 `-Diagnose` 命令行诊断模式，方便排错和提 issue

## 系统要求

- Windows 10 / 11
- Windows PowerShell 5.1（系统自带）
- 可选：Clash Verge / Mihomo / 其他本地代理
- 可选：管理员权限，仅安装防火墙规则时需要

## 快速开始

1. 解压到任意固定目录，例如 `C:\Tools\ClaudeGuard`。
2. 双击 **`Start-ClaudeGuard.bat`**。
3. 右上角出现挂件后，先确认代理正常，再右键 → **把当前 IP 设为基准**。
4. 如果要用防火墙强制封锁，双击 **`Install-Firewall.bat`**（会请求 UAC）。
5. 如果需要开机自启，双击 **`Enable-Autostart.bat`**。

> 第一次运行时 `ExpectedIP` 为空，挂件会显示“未设基准”，而不是直接显示“安全”。这是故意的：避免把已经泄露的 IP 误记成安全基准。

## 文件说明

| 文件 | 作用 |
|---|---|
| `Start-ClaudeGuard.bat` | 启动挂件 |
| `Diagnose.bat` | 在控制台输出检查结果，不打开挂件 |
| `Install-Firewall.bat` | 创建 Claude Code 的出站封锁规则（管理员） |
| `Uninstall-Firewall.bat` | 删除本项目创建的防火墙规则（管理员） |
| `Enable-Autostart.bat` | 写入当前用户开机自启 |
| `Disable-Autostart.bat` | 取消开机自启 |
| `claude-guard.ps1` | 主程序 |
| `lib\ClaudeGuard.Core.psm1` | 配置、网络、防火墙检查逻辑 |
| `config.example.ini` | 配置模板；首次运行会复制为 `config.ini` |
| `config.ini` | 你的本地配置，不会被提交到 Git |
| `state.ini` | 基准 IP 和窗口位置，自动生成，不会被提交到 Git |

## 配置

编辑 `config.ini`，保存后右键 → **重新加载配置**，或重启挂件。

| 键 | 默认值 | 说明 |
|---|---|---|
| `ProxyHost` | `127.0.0.1` | 本地代理地址 |
| `ProxyPort` | `7897` | 本地代理端口 |
| `TunAdapter` | `Meta` | TUN 网卡名 |
| `CheckTun` | `1` | 是否检查 TUN；不用 TUN 设为 `0` |
| `ExpectedIP` | 空 | 基准出口 IP；支持 IPv4/IPv6 |
| `AutoBaseline` | `0` | 设为 `1` 时，首次运行在无泄露、代理正常的情况下自动记录基准 |
| `IpServiceUrl` | `https://api.ipify.org` | 返回纯 IP 文本的服务，可替换 |
| `RefreshSeconds` | `5` | 刷新间隔，最小 2 秒 |
| `ClaudeProcessName` | `claude` | Claude Code 进程名 |
| `FirewallRulePrefix` | `Claude Code` | 防火墙规则名前缀，自动发现用 |
| `CheckFirewall` | `1` | 是否检查防火墙规则 |
| `CheckSystemProxy` | `1` | 是否检查 Windows 系统代理 |
| `ClashConfig` | 空 | Clash 配置文件路径；留空自动探测 Clash Verge |
| `CheckClashMode` | `1` | 是否检查 Clash `mode` |
| `ExpectedClashMode` | `global` | 期望的 mode；使用规则模式可改为 `rule` 或关闭检查 |

### 非 Clash Verge 用户

最少改这两项：

```ini
ProxyPort=你的本地端口
TunAdapter=你的 TUN 网卡名
```

不用 TUN 就设 `CheckTun=0`。不用 Clash 的 `mode` 检查就设 `CheckClashMode=0`。如果使用其他代理，也可以把 `CheckSystemProxy=0`，避免系统代理检查产生误报。

## 状态含义

| 状态 | 含义 | 建议 |
|---|---|---|
| ✓ 安全 | 所有启用的检查都通过 | 不用处理 |
| ⚠ 未设基准 | 还没有设置 `ExpectedIP` | 确认代理正常后右键设置 |
| ⚠ IP 异常 | 当前出口与基准不一致 | 检查节点或重新设基准 |
| ⚠ 代理已断开 | Clash/端口/TUN 异常 | Claude 连不上，但不会直连；重开代理 |
| ⚠ 防护降级 | 防火墙、系统代理或 mode 检查未通过 | 看悬停详情，运行防火墙安装脚本 |
| ✗ 正在泄露！ | Claude 有非本地 TCP 连接 | 立刻关闭 Claude Code，检查代理和防火墙 |

## 防火墙规则

`Install-Firewall.bat` 会：

1. 找到本机 `claude.exe`；
2. 删除同名旧规则（前缀为 `FirewallRulePrefix`）；
3. 为每个 `claude.exe` 创建一条出站 Block 规则；
4. 远程地址排除 `127.0.0.0/8`，其余 IPv4/IPv6 全部阻断。

这样即使代理挂掉，Claude Code 也只会连接失败，而不是回退直连。规则内容可以在“高级安全 Windows Defender 防火墙”里查看。

卸载：

```text
Uninstall-Firewall.bat
```

> 防火墙规则会阻止 Claude Code 访问非本机地址。使用前请确认 Claude Code 确实通过本地代理工作，否则它会完全无法联网。

> 规则只放行 IPv4 回环 `127.0.0.0/8`；IPv6 回环 `::1` 也会被阻断。如果你的代理只监听 `::1`，或 `localhost` 被解析为 IPv6，请让代理改为监听 `127.0.0.1`，或者不要安装防火墙规则。

## 诊断模式

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\claude-guard.ps1 -Diagnose
```

输出示例：

```text
Claude Guard v1.0.0
[OK] Clash 进程   核心运行中
[OK] 代理端口     127.0.0.1:7897
[!!] 出口 IP      未设基准
[OK] Claude 外联  0 个外部连接
```

JSON 输出，方便贴到 issue：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\claude-guard.ps1 -Diagnose -Json
```

## 隐私

- 不收集遥测，不上传进程列表、IP 或连接目标。
- 只访问 `IpServiceUrl`（默认 `https://api.ipify.org`）来查询出口 IP。
- 只读取本机进程、TCP 连接、网卡、Windows 防火墙和当前用户代理注册表。
- 不读取 Claude Code 的对话、token、cookie 或凭据。
- `config.ini` 和 `state.ini` 已在 `.gitignore` 中排除。

## 限制

- 只检查 Windows 上名为 `claude` 的进程；WSL、容器或远程开发场景可能看不到。
- 只检查 TCP，不做抓包，不分析 DNS/UDP。
- “没有外部连接”只代表当前采样时刻没有发现，不是绝对证明。
- 不能替代防火墙、代理软件或操作系统的安全策略。
- 防火墙规则依赖 `claude.exe` 路径；Claude Code 升级或换安装方式后可能需要重新运行安装脚本。

## 开发

```powershell
# 语法与隐私检查
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Syntax.ps1

# 核心逻辑测试
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Core.ps1

# 构建发布 zip
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build-Release.ps1
```

欢迎 issue 和 PR。提交前请确认没有把 `config.ini`、`state.ini`、真实 IP、用户名或路径带进仓库。

## License

MIT。见 [LICENSE](LICENSE)。

---

## English summary

Claude Guard is a small, unofficial Windows widget that watches Claude Code's outbound TCP connections and the health of a local proxy. It is read-only by default; an optional script adds Windows Firewall rules so Claude Code can only reach the local proxy. It supports configurable proxy host/port, TUN adapter, expected exit IP, firewall rule prefix, and Clash mode checks. Requires Windows 10/11 and PowerShell 5.1. Not affiliated with Anthropic.
