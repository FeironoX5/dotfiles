---
name: skill-creator
description: "Create pi skills inside the ~/.dotfiles/.agents/skills source tree (compiled to ~/.agents/skills by build.sh): bullet-only bodies, shared text from conventions/ inlined at compile time, verify via util/verify-skills.sh (the pi-discovery truth)."
compatibility: "pi >= 1.7; skills are directories with SKILL.md, discovered only from paths listed in settings.json skills"
metadata:
  source: local
  scope: user
---

# skill-creator

<<<INC:../../conventions/filesystem.md>>>

- what a skill body is
  - frontmatter, pointer bullets, and one compile-marker line; nothing else
  - shared text comes from `conventions/*.md` (inlined at compile; marker syntax is in `skills/build.sh`)
  - the default-injected global conventions file is never included, linked, or restated (it is already in the agent context)
  - `conventions/filesystem.md` is the body's only include (path facts)
- form
  - one `# <simple name>` line: lowercase, digits, hyphens; no colon, no parens
  - every other line is a recursive `-` bullet, the marker line, or blank; no prose lines
  - values, ports, flags, tables, cheat sheets, procedures live in docs, `--help`, or the owning file
  - no category words; the directory name says it
- how to add a skill
  - a dir `behavioural|conventions|util/<skill>/SKILL.md` under `~/.dotfiles/.agents/skills`; the tree is the only listing
  - pi scans no skills dir by itself: the `~/.agents/skills` entry must be in `~/.pi/agent/settings.json` and each `~/.pi/profiles/*/agent/settings.json`
  - a legacy instruction `.md` in the same dir is not restated: leave it, add a one-line `SKILL.md`
- spec and discovery
  - spec: https://agentskills.io/specification
  - pi discovery rules: `~/.local/lib/node_modules/@earendil-works/pi-coding-agent/docs/skills.md`
- owning files
  - path facts: `conventions/filesystem.md` (inlined above; never restated here)
  - compiler: `skills/build.sh`
  - check: `util/verify-skills.sh`, run after create or move
- verify
  - run `util/verify-skills.sh` (it compiles first)
  - fix until the skill name appears in the loader output with `DIAGNOSTICS: []`
