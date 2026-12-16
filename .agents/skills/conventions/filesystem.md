# filesystem

- a path fact is owned by the file or dir that holds it
  - name the owning file, or `ls` / `find -L` the owning dir, to state or check a path
  - a prose list of what exists today is a second listing; it drifts (the manifest failure)
- layer dirs are named, their contents are not
  - machine runtime state lives under `~/.config`, `~/.local`, `~/.pi`, `~/.agent-browser`
  - the versioned stow layer is `~/.dotfiles` (dot-prefixed entries stowed to `~`)
  - what exists today is `ls` / `find -L` on those dirs, never prose here
- build-defined locations (owned by the tool that defines them, not by this tree)
  - source: `~/.dotfiles/.agents/skills/` (this `conventions/` library is inside)
  - compiled deploy: `~/.agents/skills/` (real dir; `skills/build.sh` replaced the stow symlink)
  - global convention file: `~/.agents/AGENTS.md` (deploy) / `~/.dotfiles/.agents/AGENTS.md` (source)
