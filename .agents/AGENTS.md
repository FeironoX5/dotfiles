# conventions

- the tree is the only listing
  - what exists: `find -L ~/.agents/skills`, or `ls` / `find -L` on the owning dir
  - prose names no app, entry, port, or per-entry path; a prose list is a second listing that drifts
- a fact is owned by the file that states it
  - name the owning file, or run `ls` / `find -L` on the owning dir
  - a pointer names a file only while it exists on disk today (a stale name is dangling text)
- where shared text lives
  - path facts: `conventions/filesystem.md` (inlined by the compile step into skill bodies; never restated)
  - skill information: the `skill-creator` skill (carried there; the global layer never restates it)
