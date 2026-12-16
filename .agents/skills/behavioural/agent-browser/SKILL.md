---
name: agent-browser
description: "Drive a browser from the shell with the agent-browser Rust CLI: headless sessions, snapshot-and-ref interaction, screenshots, shortcuts, CDP attach. On this machine it is set up for Helium (default profile, DevTools port 9222)."
compatibility: "agent-browser >= 0.45; Helium (Chromium 158) via /usr/bin/helium"
metadata:
  source: local
  scope: user
---

# agent-browser

- Docs: https://agent-browser.dev/introduction (plus installation, configuration, sessions, cdp-mode, engines/chrome). For any flag or command: `agent-browser --help`, `agent-browser <command> --help`.
- Set up for Helium here. The values live in `~/.agent-browser/config.json` (executablePath /usr/bin/helium, cdp "9222", headed false), `~/.config/helium-browser-flags.conf` (forced DevTools port/address), and `~/.local/bin/helium-browser` (launcher). Read those files; they are the single source of truth. Helium is expected already running on 9222; plain commands attach, they do not launch, and `--profile` is never passed.
