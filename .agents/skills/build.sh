#!/usr/bin/env bash
# build.sh — compile the skill source tree into the deployed ~/.agents/skills tree.
#
# What it does: skills live as source under ~/.dotfiles/.agents/skills (versioned, may
# contain <<<INC:path>>> line markers pulling in shared text, e.g. conventions/*.md).
# build.sh translates markers into m4 includes (absolute, staged tree), runs every .md
# through m4 -P with quoting neutralized, and writes the compiled tree to ~/.agents/skills
# (replacing the old stow symlink). Source stays versioned; only compiled output deploys.
#
# Marker syntax (the line marker build.sh translates into an m4 include, relative to the file's own directory):
#     <<<INC:conventions/filesystem.md>>>
# Nested includes work (the include target is compiled from the staged tree too).
#
# m4 safety for markdown: build.sh prepends a m4_changequote(token,token) line and
# passes -P so ` codes, apostrophes, [a](b) links, # headings and "quotes" pass
# through untouched (proven by identity test in the source tree).
#
# Usage: build.sh [src] [out]   defaults: src=$HOME/.dotfiles/.agents (whole source root, incl the
# global AGENTS.md convention) out=$HOME/.agents (compiled deploy: root AGENTS.md +
# skills/ + conventions/ + util/). build.sh itself is never deployed.
set -euo pipefail
SRC="${1:-$HOME/.dotfiles/.agents}"
OUT="${2:-$HOME/.agents}"
REAL_SRC=$(realpath -m "$SRC")
# wipe compiled output only when clearly distinct from source
REAL_OUT=$(realpath -m "$OUT" 2>/dev/null || true)
if [ -n "$REAL_OUT" ] && { [ "$REAL_OUT" = "$REAL_SRC" ] || case "$REAL_OUT" in "$REAL_SRC"/*) true;; *) false;; esac; }; then
  echo "build.sh: REFUSING to wipe: OUT resolves inside SOURCE tree ($REAL_OUT inside $REAL_SRC)"; exit 2
fi
rm -rf "$OUT"
mkdir -p "$OUT"
STAGED=$(mktemp -d)
python3 - "$SRC" "$STAGED" <<'PY'
import os, re, sys
src, staged = sys.argv[1], sys.argv[2]
os.makedirs(staged, exist_ok=True)
for root, dirs, files in os.walk(src):
    dirs[:] = [d for d in dirs if d not in ("node_modules", ".git")]
    for fn in files:
        if fn in ("build.sh",):          # compiler itself is not deployed
            continue
        p = os.path.join(root, fn)
        rel = os.path.relpath(p, src).replace(os.sep, "/")
        dst = os.path.join(staged, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if not fn.endswith(".md"):
            import shutil
            shutil.copy2(p, dst)          # non-markdown: verbatim, exec bit kept
            continue
        data = open(p, encoding="utf-8").read()
        # neutralise body prose naming a prefixed m4 builtin (m4_dnl, m4_changequote,
        # m4_include, ...) so m4 never treats docs text as a macro call; the marker
        # rewrite below injects the one live m4_include we DO want AFTER this pass.
        data = re.sub(r"(?<![A-Za-z0-9_-])m4_([a-z][a-z0-9_]*)", r"m4-\1", data)
        data = "m4_changequote(___M4L___,___M4R___)\n" + data
        def repl(m):
            target = os.path.normpath(os.path.join(os.path.dirname(rel), m.group(1).strip()))
            abs_target = os.path.join(staged, target.lstrip("/"))
            return "m4_include(%s)" % abs_target
        data = re.sub(r"(?m)^[ \t]*<<<INC:\s*([^>\n]+?)\s*>>>", repl, data)
        open(dst, "w", encoding="utf-8").write(data)
print("phase1 staged:", staged)
PY
if [ -L "$OUT" ]; then rm "$OUT"; fi
rm -rf "$OUT"
mkdir -p "$OUT"
find "$STAGED" -name '*.md' -print0 | while IFS= read -r -d '' f; do
    rel=${f#$STAGED/}
    outf="$OUT/$rel"
    mkdir -p "$(dirname "$outf")"
    { m4 -P "$f" | sed '1{/^$/d}'; } > "$outf"
done
find "$STAGED" ! -name '*.md' -type f -print0 | while IFS= read -r -d '' f; do
    rel=${f#$STAGED/}
    outf="$OUT/$rel"
    mkdir -p "$(dirname "$outf")"
    cp -p "$f" "$outf"
done
rm -rf "$STAGED"
echo "build.sh: compiled $SRC -> $OUT"
