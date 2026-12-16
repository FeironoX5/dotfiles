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
SOURCE_TWO_UP="$HOME/.dotfiles/.agents/skills"  # conventions/ lives next to behavioural/util
# compile source -> deployed tree first (this is what pi discovers); source stays in dotfiles
if [ -f "$HOME/.dotfiles/.agents/skills/build.sh" ] && { [ -d "$HOME/.agents" ] || mkdir -p "$HOME/.agents"; }; then
  echo "-- build.sh (source -> compiled deploy, before checks)":
  bash "$HOME/.dotfiles/.agents/skills/build.sh" 2>&1 | sed 's/^/    /'
fi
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
# 0. compiler residue (line-anchored <<<<INC: markers>>> or changequote line) in compiled output
find "$ROOT" -type f -name '*.md' -exec grep -lE '^[[:space:]]*(<<<INC:|m4_changequote)' {} + 2>/dev/null | while IFS= read -r f; do
  echo "    compiler-residue: $f (build.sh left an untranslated marker line; m4 will not inline it)"
done
# 1. standalone .md files nested under a subdir without SKILL.md in the same dir (invisible to pi).
#    conventions/*.md (the include library) is compiled-copied verbatim on purpose; not a skill.
find "$ROOT" -type f -name '*.md' ! -name 'SKILL.md' | while IFS= read -r f; do
  case "$f" in */conventions/*) continue;; esac
  d=$(dirname "$f")
  if [ "$d" != "$ROOT" ] && { [ ! -f "$d/SKILL.md" ] && [ ! -f "$d/SKILL.md" ]; }; then
    echo "    invisible-nested-md: $f (pi only discovers SKILL.md dir roots; standalone .md only directly under a scanned root)"
  fi
done
# 2d. minimal form: source .md bodies contain only simple section names, bullet lists
#     (recursive), marker lines, and blanks; frontmatter YAML block is exempt.
minimal_check() {
  local f="$1" in_fm=0 bad=0 n=0 line
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1))
    if [ "$line" = '---' ]; then in_fm=$((1-in_fm)); continue; fi
    if [ $in_fm -eq 1 ]; then continue; fi
    case "$line" in
      '') continue;;
      '#'*)
        # simple name: '# ' + alnum start + [a-z0-9 -]*, colon-free
        if ! [[ "$line" =~ ^#\ [a-z0-9][a-z0-9\ -]*$ ]] || [[ "$line" == *:* ]]; then
          echo "    not-a-simple-section: $f:$n: $line"; bad=1
        fi
        continue;;
      '<<<INC:'*'>>>') continue;;   # compile-time marker line
      '  '-*|'- '*) continue;;       # recursive bullet (any leading spaces)
      *) echo "    not-bullet-prose: $f:$n: $line"; bad=1;;
    esac
  done < "$f"
  [ $bad -eq 0 ]
}
for T in "$SOURCE_TWO_UP" "$ROOT"; do
  [ -d "$T" ] || continue
  find "$T" -type f -name '*.md' ! -name 'build.sh' | while IFS= read -r f; do
    minimal_check "$f" || :
  done
done

# 2c. skill bodies must never reference/inline the global AGENTS.md (it is default-injected
#     into the agent context; a body inlining it double-feeds the same text).
# source-tree check (compiled bodies legitimately carry the inlined filesystem.md path fact
# "~/.agents/AGENTS.md" build location; only the source body itself must not reference it)
grep -rln 'AGENTS.md' "$SOURCE_TWO_UP" --include='SKILL.md' 2>/dev/null | while IFS= read -r f; do
  echo "    skill-body-dups-global-agents: $f (source skill body names the ambient global AGENTS.md; remove marker/line; path facts belong to conventions/filesystem.md)"
done

# 2b. dangling peer references to the conventions library from skill bodies / global AGENTS.md:
#     any mention of conventions/<name>.md must resolve to a real source file (the hba rule).
SRC_CONV="$HOME/.dotfiles/.agents/skills/conventions"
grep -rnoE 'conventions/[a-z0-9-]+\.md' "$SOURCE_TWO_UP" 2>/dev/null | sed -n 's/:.*//p' | sort -u | while IFS= read -r f; do :; done
grep -rhoE 'conventions/[a-z0-9-]+\.md' "$HOME/.dotfiles/.agents" --include='*.md' 2>/dev/null | sort -u | while IFS= read -r ref; do
  if [ ! -f "$HOME/.dotfiles/.agents/skills/$ref" ]; then
    echo "    dangling-library-ref: conventions/${ref##*/} is named but not a real file (skills tree)"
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
# 4. ~/.agents is a real dir (compiled deploy) holding a non-empty skills tree
if [ -d "$HOME/.agents" ] && [ -d "$HOME/.agents/skills" ] && find "$HOME/.agents/skills" -name 'SKILL.md' 2>/dev/null | grep -q .; then
  echo "    ok deployment: ~/.agents is a real dir with a compiled skills tree"
else
  echo "    BAD-deployment: ~/.agents missing / no compiled skills tree"
fi
echo "-- done"