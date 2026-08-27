#!/usr/bin/env bash
# Read-only diagnostics for Codex CLI behind a local or remote proxy.

set -u

backend_base="${CODEX_BACKEND_BASE:-https://chatgpt.com/backend-api/codex}"
proxy_url=""
mihomo_log=""
attempts=3
curl_timeout=15
run_codex_exec=0

usage() {
  cat <<'USAGE'
Usage: probe_codex_proxy.sh [options]

Read-only checks for Codex CLI proxy connectivity and app-server environment.

Options:
  --proxy-url URL       Explicit proxy for curl, e.g. http://127.0.0.1:<port>
  --backend-url URL     Override the Codex backend base URL
  --mihomo-log PATH     Filter a short recent window from this log
  --attempts N          Backend probe attempts, 1-10 (default: 3)
  --timeout SECONDS     Per-probe curl timeout, 1-120 (default: 15)
  --run-codex-exec      Make one real Codex model request; may consume usage
  -h, --help            Show this help

The script never edits configuration or restarts processes. It prints only
whitelisted proxy variables and redacts credentials embedded in proxy URLs.
USAGE
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 2
}

require_value() {
  [[ $# -ge 2 && -n "$2" ]] || die "$1 requires a value"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proxy-url)
      require_value "$@"
      proxy_url="$2"
      shift 2
      ;;
    --backend-url)
      require_value "$@"
      backend_base="${2%/}"
      shift 2
      ;;
    --mihomo-log)
      require_value "$@"
      mihomo_log="$2"
      shift 2
      ;;
    --attempts)
      require_value "$@"
      attempts="$2"
      shift 2
      ;;
    --timeout)
      require_value "$@"
      curl_timeout="$2"
      shift 2
      ;;
    --run-codex-exec)
      run_codex_exec=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
done

[[ "$attempts" =~ ^[0-9]+$ ]] || die "--attempts must be an integer"
(( attempts >= 1 && attempts <= 10 )) || die "--attempts must be between 1 and 10"
[[ "$curl_timeout" =~ ^[0-9]+$ ]] || die "--timeout must be an integer"
(( curl_timeout >= 1 && curl_timeout <= 120 )) || die "--timeout must be between 1 and 120"

redact_proxy_credentials() {
  sed -E 's#(://)[^/@]+@#\1<redacted>@#g'
}

print_proxy_env() {
  local name value
  for name in HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY http_proxy https_proxy all_proxy no_proxy; do
    value="${!name-}"
    if [[ -n "$value" ]]; then
      printf '%s=%s\n' "$name" "$value" | redact_proxy_credentials
    else
      printf '%s=<unset>\n' "$name"
    fi
  done
}

printf '== Tool versions ==\n'
if command -v codex >/dev/null 2>&1; then
  codex --version 2>&1 | head -n 1
else
  printf 'codex=<not found>\n'
fi
if command -v curl >/dev/null 2>&1; then
  curl --version 2>&1 | head -n 1
else
  printf 'curl=<not found>\n'
fi

printf '\n== Current shell proxy variables ==\n'
print_proxy_env

printf '\n== Codex-related processes ==\n'
if command -v ps >/dev/null 2>&1; then
  ps -u "${USER:-$(id -un)}" -o pid,ppid,etimes,stat,cmd --forest 2>/dev/null \
    | grep '[c]odex' || printf 'No Codex process visible to current user.\n'
else
  printf 'ps=<not found>\n'
fi

printf '\n== App-server proxy variables ==\n'
app_pids=""
if command -v pgrep >/dev/null 2>&1; then
  app_pids="$(pgrep -f 'codex .*app-server.*--listen' 2>/dev/null || true)"
fi
if [[ -z "$app_pids" ]]; then
  printf 'No app-server PID found.\n'
else
  while IFS= read -r pid; do
    [[ -n "$pid" ]] || continue
    printf '%s\n' "-- pid=$pid --"
    if [[ -r "/proc/$pid/environ" ]]; then
      proxy_lines="$(tr '\0' '\n' <"/proc/$pid/environ" \
        | grep -iE '^(http|https|all|no)_proxy=' \
        | sort || true)"
      if [[ -n "$proxy_lines" ]]; then
        printf '%s\n' "$proxy_lines" | redact_proxy_credentials
      else
        printf 'No proxy variables found.\n'
      fi
    else
      printf 'Environment is not readable.\n'
    fi
  done <<<"$app_pids"
fi

printf '\n== Target-specific backend probes ==\n'
if ! command -v curl >/dev/null 2>&1; then
  printf 'Skipped: curl not found.\n'
else
  client_version=""
  if command -v codex >/dev/null 2>&1; then
    client_version="$(codex --version 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1 || true)"
  fi
  probe_url="${backend_base%/}/models"
  if [[ -n "$client_version" ]]; then
    probe_url="${probe_url}?client_version=${client_version}"
  fi
  curl_args=(--silent --show-error --output /dev/null --max-time "$curl_timeout")
  if [[ -n "$proxy_url" ]]; then
    curl_args+=(--proxy "$proxy_url")
  fi
  for ((i=1; i<=attempts; i++)); do
    printf 'attempt=%d ' "$i"
    curl "${curl_args[@]}" \
      --write-out 'http=%{http_code} connect=%{time_connect}s ttfb=%{time_starttransfer}s total=%{time_total}s\n' \
      "$probe_url" || printf 'curl_exit=%d\n' "$?"
  done
  printf 'Hint: unauthenticated 401 usually proves transport reachability; 403, 000, TLS errors, and timeouts need separate investigation.\n'
fi

printf '\n== Recent proxy route evidence ==\n'
if [[ -z "$mihomo_log" ]]; then
  printf 'Skipped: pass --mihomo-log PATH when the log location is known.\n'
elif [[ ! -r "$mihomo_log" ]]; then
  printf 'Log is not readable: %s\n' "$mihomo_log"
else
  route_lines="$(tail -n 300 -- "$mihomo_log" \
    | grep -iE 'chatgpt\.com|openai\.com|ab\.chatgpt\.com' \
    | tail -n 80 || true)"
  if [[ -n "$route_lines" ]]; then
    printf '%s\n' "$route_lines"
  else
    printf 'No matching route lines in the recent window.\n'
  fi
fi

printf '\n== Optional real Codex request ==\n'
if (( run_codex_exec == 0 )); then
  printf 'Skipped by default. Re-run with --run-codex-exec if usage cost is acceptable.\n'
elif ! command -v codex >/dev/null 2>&1; then
  printf 'Skipped: codex not found.\n'
else
  codex exec --sandbox read-only 'Reply exactly: OK'
fi

printf '\nDiagnostics complete. No configuration or process state was changed.\n'
