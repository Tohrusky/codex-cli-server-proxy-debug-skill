# Codex CLI remote-proxy diagnostic playbook

Use this playbook for remote Linux hosts where Codex CLI reaches the network through Clash/Mihomo or another HTTP/SOCKS proxy. Substitute placeholders; never paste real credentials into reports or skill files.

## Failure model

Treat the path as independent layers:

1. Proxy process and selected outbound node
2. Target-specific reachability to the Codex backend
3. Codex transport: WebSocket first, HTTPS fallback, or HTTP only
4. Invocation path: direct CLI process versus long-lived `app-server`
5. Optional Apps/MCP startup
6. Authentication, quota, model availability, and sandbox warnings

Two layers can fail at once. For example, disabling Apps can remove a startup timeout while a stale app-server still lacks proxy variables.

## 1. Capture a minimal symptom matrix

Start with fresh processes and avoid reusing a TUI that is already hung.

```bash
codex --version
codex features list
codex exec --sandbox read-only 'Reply exactly: OK'
```

Then start a fresh interactive session and send a short prompt. Record only timing and error class, not conversation content or credentials.

Interpretation:

- `codex exec` succeeds but the TUI hangs: prioritize the app-server process environment and Unix-socket path.
- Both fail: prioritize node reachability, proxy variables, authentication, and quota.
- A warning about bundled `bubblewrap` is normally a sandbox prerequisite warning, not proof of network failure.
- An explicit quota/rate-limit message is not a proxy failure. Check `/status` or the exact service response.

## 2. Verify the current shell proxy environment

Set both uppercase and lowercase variables because different libraries honor different forms.

```bash
export HTTP_PROXY="http://127.0.0.1:${PROXY_PORT}"
export HTTPS_PROXY="http://127.0.0.1:${PROXY_PORT}"
export ALL_PROXY="socks5h://127.0.0.1:${PROXY_PORT}"
export NO_PROXY="localhost,127.0.0.1,::1"
export http_proxy="$HTTP_PROXY"
export https_proxy="$HTTPS_PROXY"
export all_proxy="$ALL_PROXY"
export no_proxy="$NO_PROXY"

env | grep -iE '^(http|https|all|no)_proxy=' | sort
```

If proxy URLs contain credentials, redact them before sharing output. Do not print the entire environment.

## 3. Probe the actual Codex backend

Generic search-engine access and generic proxy latency are weak evidence. Probe the same service family Codex uses:

```bash
curl -sS --max-time 15 -o /dev/null \
  -w 'http=%{http_code} connect=%{time_connect}s ttfb=%{time_starttransfer}s total=%{time_total}s\n' \
  'https://chatgpt.com/backend-api/codex/models?client_version=<installed-version>'
```

Repeat the probe several times after selecting each candidate node.

| Result | Likely meaning | Next action |
|---|---|---|
| `401` without credentials | TLS, routing, and HTTP reached the backend | Continue with Codex auth/process checks |
| `403` with an HTML or policy page | Region, egress reputation, or policy block | Try a node in a supported region |
| `000`, TLS EOF, reset | Broken node path or proxy transport | Reject the node or inspect proxy logs |
| Timeout | Routing, DNS, handshake, or overloaded node | Compare connect/TTFB and test another node |
| Stable backend response but Codex fails | Higher-layer Codex/process/config issue | Inspect Codex logs and app-server env |

Do not pick a node only because its generic latency is lowest. Prefer a node that repeatedly reaches the Codex backend and completes a real Codex request.

## 4. Distinguish direct CLI from app-server traffic

### High-signal stale-process signature

Treat this combination as a strong lead rather than a generic proxy failure:

- A fresh `codex exec` request succeeds.
- A fresh interactive TUI repeatedly waits or retries on an approximately fixed timeout.
- Codex logs show `rpc.transport="unix_socket"`, so the TUI request is served through an existing app-server.
- The `codex ... app-server --listen ...` process has been running since before the proxy was enabled.
- The current shell has proxy variables but `/proc/<app-server-pid>/environ` does not, or the values differ.

The direct process and the TUI are then using different network environments. Starting Clash or exporting proxy variables in a newer shell cannot retroactively update an existing process environment.

List only relevant processes:

```bash
ps -u "$USER" -o pid,ppid,etimes,stat,cmd --forest | grep '[c]odex'
pgrep -af 'codex .*app-server.*--listen'
```

Inspect only whitelisted proxy variables in the exact app-server process:

```bash
env | grep -iE '^(http|https|all|no)_proxy=' | sort
tr '\0' '\n' </proc/<app-server-pid>/environ \
  | grep -iE '^(http|https|all|no)_proxy=' \
  | sort
```

If the shell has proxy variables but the app-server does not, the service likely started before the proxy environment was configured. This explains the common split where `codex exec` works but a desktop-integrated TUI uses `rpc.transport="unix_socket"` and stalls.

Keep diagnosis and mutation separate: confirm the mismatch read-only first, then request authorization to restart the exact app-server. After it restarts, resolve the new PID and repeat the same whitelisted environment check before testing the TUI.

Before restarting anything:

- Confirm the PID, parent, command line, owner, age, and whether other tasks share it.
- Warn that the desktop/remote workspace may reconnect temporarily.
- Exit active TUIs first and prefer the supervisor's normal restart path.
- Use graceful termination before stronger signals. Do not use `kill -9` without explicit authorization and a verified recovery path.
- After automatic restart, inspect the new PID's whitelisted proxy variables.

Do not hand-launch a replacement unless the normal supervisor cannot recover and its required arguments, environment, and logging are understood.

## 5. Inspect Codex logs without leaking secrets

The exact database filename and schema can change. Locate recent candidates first:

```bash
find "${CODEX_HOME:-$HOME/.codex}" -maxdepth 2 -type f \
  \( -name '*log*.sqlite' -o -name '*.db' \) -printf '%T@ %p\n' \
  | sort -nr | head
```

Inspect tables and schema before querying:

```bash
sqlite3 -readonly '<codex-log-db>' '.tables'
sqlite3 -readonly '<codex-log-db>' '.schema logs'
```

Query a small recent window and filter for diagnostic targets. Adapt column names to the discovered schema.

```bash
sqlite3 -readonly -cmd '.mode list' '<codex-log-db>' \
  "SELECT ts, level, target, feedback_log_body
   FROM logs
   WHERE target LIKE '%responses%'
      OR target LIKE '%codex_http_client%'
      OR target LIKE '%codex_mcp%'
      OR feedback_log_body LIKE '%request timed out%'
      OR feedback_log_body LIKE '%unix_socket%'
   ORDER BY id DESC LIMIT 200;"
```

Useful indicators include:

- `responses_websocket` or WebSocket retry events
- `responses_retry` and HTTPS fallback
- `codex_http_client`
- `codex_mcp` or `codex_apps`
- `rpc.transport="unix_socket"`
- `request timed out`
- `invalid transport`

Never dump entire databases, auth files, or unbounded logs into chat.

## 6. Verify the actual Clash/Mihomo route

Do not assume a fixed installation path. Locate the process, service definition, or log path supplied by the operator. Filter a short recent window:

```bash
tail -n 300 '<mihomo-log>' \
  | grep -iE 'chatgpt\.com|openai\.com|ab\.chatgpt\.com'
```

Use these lines to confirm that the test request appeared after the node switch and was routed through the intended outbound policy. Model output alone cannot prove the selected route.

## 7. Handle optional Apps/MCP startup separately

On CLI versions that expose the feature flag, prefer the CLI command:

```bash
codex features list
codex features disable apps
```

This normally writes an equivalent feature setting such as:

```toml
[features]
apps = false
```

Do not assume the internal Apps server is a user-configurable `[mcp_servers.*]` entry. On some versions, forcing an `enabled` field there produces `invalid transport`. Confirm behavior with the installed CLI and current official documentation.

Rollback:

```bash
codex features enable apps
```

Disabling Apps is a diagnostic isolation step; it does not repair missing proxy variables in a long-lived app-server.

## 8. Isolate WebSocket-specific failures

Some CLI versions attempt WebSockets before falling back to HTTPS. A proxy can permit HTTPS while breaking WebSocket upgrade or long-lived connections. Evidence includes repeated WebSocket retries followed by `Falling back from WebSockets to HTTPS transport` and a timeout.

When current CLI documentation confirms these keys, an HTTP-only provider can isolate the issue while retaining ChatGPT login:

```toml
model_provider = "openai_http"

[model_providers.openai_http]
name = "OpenAI HTTP only"
base_url = "https://chatgpt.com/backend-api/codex"
wire_api = "responses"
requires_openai_auth = true
supports_websockets = false
```

Before editing:

1. Back up `~/.codex/config.toml` with a timestamp.
2. Preserve unrelated settings and comments where possible.
3. Validate the configuration with the installed CLI.
4. Start a fresh process; do not reuse an old connection pool.

Rollback by restoring the backup or the previous `model_provider`. This configuration is version-sensitive, so check current official OpenAI documentation or the installed source/schema rather than treating it as permanent API.

## 9. Validation ladder

After each change, validate in this order:

1. Current shell contains the intended proxy variables.
2. Repeated backend probes have a stable, interpretable HTTP result.
3. `codex exec` returns the exact short reply.
4. A fresh interactive TUI returns a short reply.
5. If used, the new app-server PID contains the intended proxy variables.
6. Recent Clash/Mihomo logs show the request on the intended outbound node.
7. Codex logs no longer show the original timeout/retry pattern.

If a node changes, restart the affected Codex process before concluding the A/B test; stale sockets and connection pools can hide the effect.

## 10. Rollback checklist

- Restore the timestamped Codex config backup.
- Re-enable Apps if it was disabled only for diagnosis.
- Restore the previous model provider.
- Return the selector to the previous known-good node if required.
- Restart the exact app-server again with the intended environment.
- Re-run the same validation ladder and retain only sanitized evidence.

## Sanitized reporting template

```text
CLI version: <version>
Direct exec: <success | error class>
Fresh TUI: <success | error class>
Backend probe: <HTTP code and timing only>
App-server proxy env: <present | missing | mismatch>
Apps feature: <enabled | disabled>
Transport evidence: <WebSocket | HTTPS fallback | HTTP only>
Proxy route evidence: <candidate node label, sanitized>
Change applied: <reversible change>
Rollback available: <yes/no and method>
```
