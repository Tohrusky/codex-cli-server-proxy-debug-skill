---
name: codex-cli-server-proxy-debug-skill
description: Diagnose and safely fix Codex CLI connectivity on a remote Linux host behind Clash/Mihomo or another local proxy. Use when codex exec works but the TUI hangs, Codex falls back from WebSockets to HTTPS, Apps/MCP startup times out, a long-lived app-server missed proxy variables, or candidate proxy nodes behave differently for the Codex backend.
---

# Codex CLI Server Proxy Debug

Use an evidence ladder. Do not assume that access to a generic website proves that Codex traffic works.

## Guardrails

- Never expose passwords, tokens, cookies, account identifiers, SSH aliases, host addresses, usernames, project paths, subscription names, or full environment/config dumps.
- Print only the proxy variables and log fields required for diagnosis. Redact credentials embedded in proxy URLs.
- Treat process interruption and config edits as mutations. Resolve exact targets, preserve backups, explain impact, and obtain authorization before disrupting a shared app-server or remote workspace.
- Separate network failures from authentication, quota, sandbox-prerequisite, and model-service failures.
- Verify version-sensitive configuration against current official OpenAI documentation or the installed CLI before applying it.

## High-signal diagnosis: stale app-server

Prioritize a stale background service when `codex exec` succeeds but the interactive TUI retries or hangs, Codex logs show `rpc.transport="unix_socket"`, and the serving `codex ... app-server --listen ...` process predates proxy setup. The fresh `codex exec` process can inherit the current shell proxy while the older app-server cannot; enabling Clash later does not retroactively modify `/proc/<pid>/environ`.

First perform a read-only comparison between the current shell's whitelisted proxy variables and the exact app-server process environment. Only after confirming the mismatch should you restart that specific background service, with authorization and a verified recovery path. Then verify the new PID inherited the intended proxy variables and test a fresh TUI.

## Workflow

1. Establish the symptom matrix with a fresh process: current CLI version, `codex exec`, interactive TUI, and whether the request travels through a long-lived app-server.
2. Verify the shell has uppercase and lowercase `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, and `NO_PROXY` as appropriate.
3. Probe the actual Codex backend through the proxy. Interpret an unauthenticated `401` as transport reachability; investigate `403`, TLS errors, and timeouts separately.
4. Compare the current shell's proxy variables with `/proc/<app-server-pid>/environ`. A long-lived service started before proxy setup can make `codex exec` work while the TUI hangs.
5. Inspect recent Codex SQLite logs and Clash/Mihomo route logs for WebSocket retries, HTTPS fallback, Apps/MCP timeouts, Unix-socket routing, and the selected outbound node.
6. Apply the smallest reversible fix: change an unusable node, restart the exact stale service with the intended environment, disable the optional Apps feature, or configure an HTTP-only provider when current CLI support is confirmed.
7. Re-run the validation ladder from a fresh process and record evidence for each layer.

Run `scripts/probe_codex_proxy.sh --help` for a safe, read-only first pass. Add `--run-codex-exec` only when a real model request and its usage cost are acceptable.

Read [references/diagnostic-playbook.md](references/diagnostic-playbook.md) for commands, interpretations, restart safety, version-sensitive configuration, and rollback steps.

When the host uses [`nelvko/clash-for-linux-install`](https://github.com/nelvko/clash-for-linux-install), read [references/clash-for-linux-install-quick-ops.md](references/clash-for-linux-install-quick-ops.md) for the relevant `clashctl` commands and the environment-inheritance caveat.
