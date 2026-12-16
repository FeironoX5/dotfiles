#!/bin/bash
# util/verify-skills.sh — check that pi actually discovers the skills in ~/.agents/skills.
# Usage: util/verify-skills.sh [skills-dir]
# Reports: discovered skill names (via pi's real loader), loader diagnostics, and the
# static gotchas that silently hide skills (nested standalone .md, unquoted frontmatter
# values with ": ", name rule violations, missing settings.json entry, broken ~/.agents symlink).
set -u
SKILLS_DIR="${1:-$HOME/.agents/skills}"
ROOT=$(readlink -f "$SKILLS_DIR" 2>/dev/null || printf '%s' "$SKILLS_DIR")
echo "skills dir: $SKILLS_DIR -> $ROOT"
PI_DIST=$(ls -d "$HOME/.local/lib/node_modules/@earendil-works/pi-coding-agent/dist/core/skills.js" 2>/dev/null | head -1)
if [ -n "$PI_DIST" ]; then
  echo "-- pi loader (includeDefaults=false, '~/.agents/skills' path, cwd $HOME):"
  node --input-type=module -e "
import {loadSkills} from 'file://$PI_DIST';
const res = loadSkills({agentDir: '$HOME/.pi/agent', skillPaths: ['~/.agents/skills'], cwd: '$HOME', includeDefaults: false});
console.log('SKILLS: ' + res.skills.length);
res.skills.forEach(s => console.log(' - ' + s.name + ' | ' + s.filePath));
console.log('DIAGNOSTICS: ' + JSON.stringify(res.diagnostics));
" 2>&1 | sed 's/^/    /'
else
  echo "    pi dist not found at default path; set PI_DIST to core/skills.js"
fi
echo "-- static checks"
# 1. standalone .md files nested under a subdir without SKILL.md in the same dir (invisible to pi)
find "$ROOT" -type f -name '*.md' ! -name 'SKILL.md' | while IFS= read -r f; do
  d=$(dirname "$f")
  if [ "$d" != "$ROOT" ] && { [ ! -f "$d/SKILL.md" ] && [ ! -f "$d/SKILL.md" ]; }; then
    echo "    invisible-nested-md: $f (pi only discovers SKILL.md dir roots; standalone .md only directly under a scanned root)"
  fi
done
# 2. SKILL.md frontmatter: unquoted description containing ': ', name rule
find "$ROOT" -type f -name 'SKILL.md' | while IFS= read -r f; do
  name=$(sed -n 's/^name: //p' "$f" | head -1)
  desc=$(sed -n 's/^description: //p' "$f" | head -1)
  case "$name" in
    '') echo "    missing-name: $f";;
    *[!a-z0-9-]*|'-'*|*-'') echo "    bad-name: $f -> $name";;
  esac
  case "$desc" in
    '"'*) :;;
    *': '*) echo "    unquoted-desc-colon: $f (YAML sees nested mapping; quote the description)";;
  esac
done
# 3. settings.json entries pointing at ~/.agents/skills (global + every profile)
for s in "$HOME/.pi/agent/settings.json" "$HOME/.pi/profiles"/*/agent/settings.json; do
  if [ -f "$s" ]; then
    if grep -q '"~/.agents/skills"' "$s" || grep -q '"'"$ROOT"'"' "$s"; then
      echo "    ok settings: $s"
    else
      echo "    MISSING-skills-entry: $s (pi does not scan ~/.agents/skills by default)"
    fi
  fi
done
# 4. ~/.agents symlink resolves into ~/.dotfiles/.agents
TARGET=$(readlink -f "$HOME/.agents" 2>/dev/null)
if [ "$TARGET" = "$HOME/.dotfiles/.agents" ]; then
  echo "    ok symlink: ~/.agents -> $TARGET"
else
  echo "    BAD-symlink: ~/.agents -> $TARGET (expected $HOME/.dotfiles/.agents)"
fi
echo "-- done"