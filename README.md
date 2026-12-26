>>> (26/11) 新版本 codex cli 似乎已经没有这个问题了，仅供参考

# Codex CLI Server Proxy Debug Skill

一个可复用的 Codex skill，用于排查远端 Linux 服务器上 Codex CLI 经 Clash/Mihomo 代理时出现的卡住、超时、WebSocket 回退、Apps/MCP 启动失败和节点可用性差异。

## 核心经验

最值得优先检查的故障模式是：`codex exec` 能正常返回，但交互 TUI 一直重试；日志同时显示 `rpc.transport="unix_socket"`。这通常意味着 TUI 请求实际经过一个早于代理配置启动的长期运行 `app-server`。

新启动的 `codex exec` 会继承当前 Shell 的代理变量，旧 app-server 则不会。后来执行 `clashctl on` 或重新 `export` 环境变量，也不能追溯修改已运行进程的 `/proc/<pid>/environ`。应先只读核对环境差异，确认后再安全重启准确的后台进程，并检查新 PID 是否继承代理。

## 内容

- [`SKILL.md`](SKILL.md)：触发条件、核心判断和安全边界。
- [`references/diagnostic-playbook.md`](references/diagnostic-playbook.md)：完整诊断链、日志分析、修复与回滚。
- [`references/clash-for-linux-install-quick-ops.md`](references/clash-for-linux-install-quick-ops.md)：[`nelvko/clash-for-linux-install`](https://github.com/nelvko/clash-for-linux-install) 的简明操作及 Codex 注意事项。
- [`scripts/probe_codex_proxy.sh`](scripts/probe_codex_proxy.sh)：默认只读的环境、进程和目标后端探针。

## 使用

将仓库放入 Codex 的 skills 目录，或直接让 Codex 使用此目录中的 skill：

```text
$codex-cli-server-proxy-debug-skill
```

在远端 Linux 主机上先查看探针参数：

```bash
bash scripts/probe_codex_proxy.sh --help
```

脚本默认不会修改配置、重启进程或调用模型。只有显式添加 `--run-codex-exec` 才会发起一次可能消耗额度的真实 Codex 请求。

## 隐私与安全

技能使用占位符和通用示例，不保存真实用户名、主机、IP、密码、订阅地址、节点名称、访问密钥或项目路径。进程重启和配置修改必须在只读诊断完成后单独确认。
