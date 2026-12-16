---
name: skill-creator
description: "Create pi skills with minimum duplication and one-way information flow: one SKILL.md dir per skill, quoted frontmatter, thin wrappers for legacy .md, facts owned by their own files, and verification via util/verify-skills.sh."
compatibility: "pi >= 1.7; skills are directories with SKILL.md, discovered only from paths listed in settings.json skills"
metadata:
  source: local
  scope: user
---

# skill-creator

How to add a skill to this machine's `~/.dotfiles/.agents/skills` tree so a fresh pi session lists it. Everything below is a pointer; the rules live in the places linked, not here.

- Spec: https://agentskills.io/specification (frontmatter fields, name rules `^[a-z0-9-]+$`, name <= 64, description <= 1024, descriptions must be non-empty). Pi's discovery rules and the system-prompt block: `~/.local/lib/node_modules/@earendil-works/pi-coding-agent/docs/skills.md`.
- The gotchas are encoded as machine checks, not prose: run `util/verify-skills.sh` (in this tree) after creating or moving a skill. It runs pi's real loader (`loadSkills` from the package's `core/skills.js`) with `~/.agents/skills`, prints discovered names + diagnostics, and flags what silently hides skills: nested standalone `.md`, unquoted frontmatter values containing `": "`, bad names, a missing `skills` entry in `~/.pi/agent/settings.json` and each `~/.pi/profiles/*/agent/settings.json`, and a broken `~/.agents` symlink. Fix until your skill name appears with zero diagnostics.
- Form: a directory `behavioural|conventions|util/<skill>/SKILL.md` (recursive discovery only finds `SKILL.md` dir roots). Legacy instruction files (`hba.md`, `AGENTS.md`) are not restated: leave them in place and add a same-dir `SKILL.md` whose body is one line, "read `<file>` in this dir", plus frontmatter. The manifest `skills/AGENTS.md` gets one line: `skills/<path>/SKILL.md — <what it routes to>`; manifests are not skills themselves (no frontmatter).
- Body of a new skill: frontmatter (name, quoted description, compatibility, metadata), then at most: (1) the docs/spec link, (2) where this machine's owning files live, (3) the `--help` instruction. Values, ports, flags, tables, cheat sheets, and procedures that docs, `--help`, or an owning config file already state are never restated here — link the file that states them. No category words; the directory says it.
- Pointers are one-way and only to peers that exist: `<peer> owns <thing>; this skill does not restate it`. Do not name a peer in frontmatter or body unless its `SKILL.md` exists today (deleted peers leave dangling text).
- Placement: pick the existing category by what the skill routes, not by adding a line about it.
- Verification order: write file -> `chmod +x` any util it points to -> run `util/verify-skills.sh` -> see the name listed, diagnostics `[]`. Only then is it in a fresh pi session from any cwd.
