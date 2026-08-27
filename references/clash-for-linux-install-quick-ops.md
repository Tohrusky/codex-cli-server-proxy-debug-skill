# clash-for-linux-install quick operations

This note applies when the remote Linux host uses [`nelvko/clash-for-linux-install`](https://github.com/nelvko/clash-for-linux-install). The project currently manages Mihomo/Clash through `clashctl`; use `clashctl -h` as the installed-version authority.

## Everyday commands

```bash
clashctl on              # Start the proxy service and enable proxy vars in this shell
clashctl off             # Stop the service and disable proxy vars in this shell
clashctl status          # Show core status
clashctl ui              # Show the Web dashboard address

clashctl sub add '<subscription-url>'
clashctl sub update
clashctl node            # Select a policy group or node

clashctl -h              # Show all commands supported by this installation
```

The project also provides shell-friendly aliases such as `clashon`, `clashoff`, `clashui`, and commonly `clashnode`. If an alias is unavailable in a non-interactive shell, use the corresponding `clashctl` command or load the project's shell integration; do not assume a standalone `clash` command exists.

## Service-only and environment-only control

The official usage guide documents:

```bash
clashon -s               # Service only; does not enable proxy vars in this shell
clashoff -e              # Environment only; clears proxy vars in this shell
```

Check `clashctl on -h` or `clashctl -h` before relying on option aliases in a different release.

## Codex-specific sequence

After enabling the proxy, verify only the relevant variables:

```bash
env | grep -iE '^(http|https|all|no)_proxy=' | sort
```

Then perform the target-specific backend probe described in [diagnostic-playbook.md](diagnostic-playbook.md). A generic website test or the node list's generic latency is not sufficient evidence for Codex.

Important: `clashctl on` changes the current shell environment; it cannot inject proxy variables into a Codex app-server that was already running. If `codex exec` works while the TUI hangs and logs show `rpc.transport="unix_socket"`, compare the current shell with `/proc/<app-server-pid>/environ`. Confirm the mismatch before restarting the exact app-server, then verify the replacement PID inherited the proxy.

After changing nodes, start a fresh Codex process so stale sockets and connection pools do not contaminate the A/B test. Confirm the route from the Web dashboard's recent logs or a short sanitized Mihomo log window.

## Web dashboard safety

Use `clashctl ui` or `clashui` to obtain the dashboard address. Prefer an SSH port forward instead of exposing the dashboard publicly. If exposure is necessary, configure and rotate its access secret according to the upstream guide.

## Upstream references

- [Project README and quick start](https://github.com/nelvko/clash-for-linux-install)
- [Official usage wiki](https://github.com/nelvko/clash-for-linux-install/wiki)

The upstream commands may change. Re-check these pages and `clashctl -h` before changing installation, subscription, service, or TUN configuration.
