---
name: agent-browser
description: "Use agent-browser (CLI at ~/.local/bin/agent-browser, v0.45.1) headless against the already-running Helium on DevTools 9222 of this machine's default profile; attach via plain commands, never pass --profile, values live in the owning files only."
compatibility: "pi (headless shell); agent-browser 0.45.1 at ~/.local/bin/agent-browser"
metadata:
  source: local
  scope: user
---

# agent-browser

- docs
  - https://agent-browser.dev (introduction, installation, configuration, sessions, cdp-mode, engines/chrome)
  - flags: `agent-browser --help`, `<cmd> --help` (there is no `schema` command)
- owning files (the only values; never restate them)
  - `~/.agent-browser/config.json` (executablePath / cdp / headed: stated there)
  - `~/.config/helium-browser-flags.conf` and `~/.local/bin/helium-browser` (Helium DevTools launcher)
- attach, not launch
  - while Helium is up on its DevTools port, a plain `agent-browser ...` attaches to the shared Helium window (default profile: cookies, extensions)
  - never pass `--profile`: it sets Chrome `--user-data-dir` and drops the default profile
  - if the DevTools port is dead, the launch falls back to `executablePath` (Helium wrapper), not Chrome-for-Testing
- no skill owns interactive real-user-browser work on this machine
