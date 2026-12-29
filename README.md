# Dotfiles & system registry

Personal configuration and a registry of what this machine runs: apps, fonts, shell, input remaps, Helium bookmarks. Keep it in sync with the private companion repos listed below.

_Last updated: 2026-12-29 · Fedora Linux 44 Server (Workstation use) · user `glebkiva` (uid 1000) · niri 26.04 / Wayland_

---

## 1. Machine baseline

| Piece | Value |
|---|---|
| OS | Fedora Linux 44 (Server Edition), kernel 7.2.8-200.fc44.x86_64 |
| Session | niri 26.04 (Wayland), greeter `greetd` → `lniri-session` |
| Shell | zsh 5.9 + oh-my-zsh, starship 1.28, zoxide, fzf, ghostty shell integration |
| Root FS | LVM `fedora-root` (XFS) over 3 PVs; `/boot` XFS + `/boot/efi` vfat |
| Default browser | Helium (`~/.local/bin/helium-browser`, `/opt/helium/helium-wrapper`) |
| Default terminal | kitty (`~/.local/kitty.app`) and Ghostty (`/usr/bin/ghostty`, `Mod+Q`) |
| Editor | Zed (`~/.local/zed.app/bin/zed`) |
| Launcher | Vicinae (`vicinae`, `Mod+Space`; config in `.config/vicinae`) |
| Status bar | waybar + AGS; notifications mako |
| Mouse/keys | keyd (system) + xremap (user), see §7 |

---

## 2. Restore / bootstrap

1. Clone this repo to `~/.dotfiles` (and the private companion repos if you had them: `fonts`, `zotero`, Obsidian vaults `space`, `Personal`, `study-notes`).
2. Re-create the symlinks from `~/.dotfiles` into `~` (the `.config/*`, `.zshrc`, `.bash_profile`, `.gitconfig`, `.Xresources`, `.p10k.zsh`, `scripts/*`, `ansible`, `.ansible/*` links). `.stow-local-ignore` ignores `*.md`, `README*`, `.git`, `system/`, `.gitignore`.
3. System-only files are kept in the repo but not stowed:
   ```bash
   sudo install -Dm644 ~/.dotfiles/system/keyd/default.conf /etc/keyd/default.conf
   sudo systemctl enable --now keyd
   ```
   udev rule needed by xremap: `/etc/udev/rules.d/99-uinput.rules` → `KERNEL=="uinput", GROUP="input", MODE="0660"`, and user in group `input`.
4. `xremap`: `cargo install xremap` (v0.14.18 used), restore `~/.config/xremap/config.yml` + `~/.config/systemd/user/xremap.service` + drop-in from this repo, `systemctl --user daemon-reload && systemctl --user enable --now xremap.service`.
5. Fonts: clone the private `fonts` repo into `~/.local/share/fonts` and run `fc-cache -f`.
6. Zotero: clone the private `zotero` repo into `~/Zotero`.
7. Passwords/keys are **not** in this repo (see `.gitignore`): restore `Passwords.kdbx` + `~/keys/keepassxckey`, `~/.local/share/keyrings`, `~/.ssh`, browser login DBs from your encrypted backup / Telegram Saved Messages.
8. Package sources: 21 COPR repos, RPM Fusion, Docker CE, Google Chrome, VS Code/VSCodium, Warp, Tele, k3s, Flatpak (56 apps), snap (core26, lxd, snapd). Key packages: `docker`, `postgresql`, `libvirtd`, `keyd`, `greetd`, `snapd`, `flatpak`, `xremap`(cargo), `gh`, `yarn`/`pnpm`/`bun`, `uv`, `fvm`/Flutter, `typst`.

---

## 3. Repository layout

```
.dotfiles/
├── .config/                 # stowed configs: albert, fastfetch, ghostty, hypr, kitty,
│                            # lavalauncher, mako, niri, nvim, qutebrowser, rofi,
│                            # starship.toml, vicinae, waybar, xdg-desktop-portal, zed,
│                            # xremap/, systemd/user/xremap.*
├── .agents/                 # agent skills & conventions (AGENTS.md)
├── .ssh/config              # symlinked to ~/.ssh/config (keys themselves not tracked)
├── scripts/                 # ~/scripts tools: vpn helpers, ai-sidebar, wallpapers,
│                            # control_center, wifi, bluetooth, niri_switch, codeforces,
│                            # letterboxd, lichess, pi-herdr-shell, setup-mcp-secrets
├── pi-tele-bridge/          # Pi ↔ Telegram bridge source
├── system/keyd/default.conf # system keyd config (copy to /etc/keyd/default.conf)
├── .zshrc .bash_profile .gitconfig .Xresources .p10k.zsh
└── README.md                # this registry (ignored by stow)
```

---

## 4. Registry of apps I use

Frequency estimated from shell history, XDG recent-files stats (`~/.local/share/recently-used.xbel`), niri keybinds, autostart and `.desktop` entries.

### Core / most used

| App | How it runs | Config / data | Notes |
|---|---|---|---|
| **Zed** | `~/.local/zed.app/bin/zed`, desktop `dev.zed.Zed` | `~/.config/zed` → dotfiles | main editor |
| **Helium** | `/opt/helium/helium-wrapper`, `~/.local/bin/helium-browser`, desktop `helium.desktop` | `~/.config/net.imput.helium` | default browser, `Mod+E`; web-app entries: Todoist, YouTube, Letterboxd, lichess, Compass, Spotify(Chrome) |
| **kitty** | `~/.local/kitty.app/bin/kitty` | `~/.config/kitty` → dotfiles | terminal + URL launcher |
| **Ghostty** | `/usr/bin/ghostty` | `~/.config/ghostty` → dotfiles | `Mod+Q` terminal |
| **Obsidian** | flatpak `md.obsidian.Obsidian` | vaults: `~/Obsidian/{Personal,itmo-notes,general,work,Заметки по учёбе}`, `~/Notes/Obsidian/space/space` | `Mod+M` opens Personal |
| **Telegram** | flatpak `org.telegram.desktop` | `~/.var/app/org.telegram.desktop` | GUI |
| **tele** | `~/.local/bin/tele` CLI + `tele.service` | `~/.config/tele/config.yml`; state `~/.local/state/tele` | terminal Telegram client, also used for Saved Messages |
| **KeePassXC** | autostart `keepassxc --keyfile ~/keys/keepassxckey ~/Passwords.kdbx --minimized` | `~/.config/keepassxc` | password DB |
| **Bitwarden** | autostart / desktop | `~/.config/Bitwarden` | second vault |
| **Vicinae** | `vicinae server` at startup, `vicinae toggle` (`Mod+Space`) | `~/.config/vicinae` → dotfiles; data `~/.local/share/vicinae` | launcher / clipboard history |
| **pi** | `~/.local/bin/pi` + profiles in `~/.pi` | `~/.pi` | coding agent most used in shell |
| **codex** | npm-global `@openai/codex`, `~/.local/bin/codex` | `~/.codex` | coding agent |
| **Docker** | `docker.service`, Docker Desktop | `~/.docker`, `/var/lib/docker` | container workloads |
| **GNS3** | `~/.local/bin/gns3` | `~/GNS3` | network lab |
| **Chromium / Zen / Firefox** | flatpak/system | `.config/chromium`, `.var/app/org.chromium.Chromium`, `.var/app/app.zen_browser.zen`, `.mozilla`, `.zen` | secondary browsers; Firefox handles some x-schemes |
| **Anki** | flatpak `net.ankiweb.Anki` | `~/.var/app/net.ankiweb.Anki` | flashcards |
| **Zotero** | flatpak `org.zotero.Zotero` | `~/Zotero` (private repo) | library + attachments |
| **Flutter / Dart / fvm** | `fvm`, `dart`, `flutter` in PATH | `~/fvm`, `~/.pub-cache`, `~/.dartServer` | mobile projects |
| **Node / yarn / pnpm / bun** | system + nvm + corepack | `~/.nvm`, `~/.yarn`, `~/.npm`, `~/.bun` | JS toolchain |
| **Python / uv** | system python + `~/.local/bin/uv`, venvs | `~/.venvs`, `~/.cache/uv` | tooling |
| **Typst** | `typst` CLI | — | reports/slides |
| **yt-dlp** | `~/.local/bin/yt-dlp` | — | media download |
| **GitHub CLI** | `gh` (keyring auth as `FeironoX5`) | `~/.config/gh` | repos/auth |
| **rclone** | `~/.local/bin/rclone` | `~/.config/rclone` | cloud/backups |
| **Multitool** | `~/AppImages/multitool-x64.AppImage`, desktop `multitool.desktop` | `~/.config/ai.gigatool.desktop`, `~/.local/share/gigatool` | desktop assistant |

### Autostart (`~/.config/autostart` + niri `spawn-at-startup`)

Bitwarden · Happ · ktalk · LinNote · KeePassXC · Xwayland Video Bridge.
Niri startup: `vicinae server`, `dock -d` (`~/.local/bin/dock`), `awww-daemon`, `waybar`, `type-hotkey-fix`, `niri-float-sticky`, quickshell screenshot host (`QML_IMPORT_PATH=~/.local/share/pond-interface qs -p ~/.config/quickshell-screenshot/shell.qml`).

### User systemd services (enabled)

| Unit | Purpose |
|---|---|
| `ags.service` | AGS shell widgets (`~/.config/ags`) |
| `ciadpi.service` | ByeDPI proxy (`~/ciadpi/ciadpi-core`, `~/.config/byedpi.conf`) |
| `compass-drive-backup.timer` | hourly encrypted Google Drive backup of Compass data (rclone `compass-drive-crypt:backups`) |
| `figma-agent.service`, `figma-fonthelper.service`, `figma-fonthelper-updater.service` | Figma local helper |
| `gym-riddler.service` | `/usr/local/bin/gym-riddler.py` |
| `hba.service` | hba browser-agent daemon (`~/.local/bin/hba`) |
| `mako.service` | notifications |
| `nekobox-vpn.service` | NekoBox VPN GUI/core |
| `random-playlist.service` | local http.server on 127.0.0.1:8765 from `Projects/misc/random-playlist` (project removed) |
| `tele.service` | tele daemon (Telegram, headless) |
| `xremap.service` | key remapper, `--ignore "AT Translated Set 2 keyboard"` |
| `ydotoold.service` | ydotool daemon |
| `wireplumber.service` | audio session manager |

System enabled services include docker, postgresql, libvirtd, keyd, greetd, sshd, firewalld, chronyd, avahi, bluetooth, ModemManager, snapd/lxd, systemd-resolved, power-profiles-daemon, smartd, sysstat. Custom system units: `goxray.service`, `xray.service`, `xray-vpn.service`, `sing-box.service.d`, `happd.service`, `ollama.service`, `k3s.service`, `intro-exp-env.service/target`, `minimal.target`.

### Niri key -> app bindings (`~/.config/niri/config.kdl`)

`Mod+Q` ghostty · `Mod+E` helium · `Mod+D` Todoist (Helium app) · `Mod+C` Compass (local Helium app) · `Mod+N` Whisp · `Mod+B` Buffer · `Mod+M` Obsidian (Personal) · `Mod+T` Dialect · `Mod+V` Vicinae clipboard · `Mod+Space` Vicinae toggle · `Mod+R` wallpaper launcher · `Mod+Escape` hyprlock · `Mod+slash`/`Mod+Period` ai-sidebar toggle · `Mod+0` toggle-gamma · `Print`/`Mod+S`/`Mod+Shift+S` pond-screenshot region · `Ctrl+Print` out · `Alt+Print` win.

### User desktop entries (`~/.local/share/applications`)

- **AppImages**: Todoist, Sioyek, Huly, flare, ReYohoho, FromScratch, LearnHarness, Mochi, MultiTool, HPR, Type (via `/home/glebkiva/Applications`), `AppImages/multitool-x64.AppImage`.
- **Helium web apps**: YouTube, Todoist, Letterboxd, lichess.org, Compass (`~/.local/share/applications/chrome-*.desktop`, `compass-helium.desktop`).
- **JetBrains Toolbox**: CLion 2025.2.4, IntelliJ IDEA Ultimate 2025.2.3, Rider 2025.2.4, WebStorm 2025.3.2 (also 2024.3.4), Android Studio Rabbit 1 2026.2.1, Fleet, JetBrains Toolbox.
- **Editors**: Zed, Zed Preview, Delta, kitty, Waytator.
- **Games/tools**: Steam (Deadlock, Undertale, Proton 9.0, runtimes), HYPERFIGHT, GNS3; Wine extensions under `~/.wine-etester`.

### Flatpak apps (56)

Dialect · Zen · Ricochlime · Bitwig Studio · Postman · Foliate · Pods · Flatseal · Alpaca · Orion Beta (×2) · Logseq · OBS Studio · Blanket · pwvucontrol · Folio · Bruno · Protégé · Reaper · Planify · Twain · Alexandria · Focus Timer · Mini Text · Breathing · QDirStat · Whisp · Schedule · Newsflash · Upscaler · Headlamp · Mission Center · WebTorrent · Obsidian · Anki · Tiny Crate · Lutris · Keypunch · Ardour · Fedora Media Writer · FileZilla · Notorious · GIMP · Characters · Image Viewer (Loupe) · Video Player (Showtime) · Fonts · Buffer · Arianna · Ark · Kdenlive · Ladybird · ONLYOFFICE Desktop Editors · Telegram · Zotero · Zrythm.

Also installed: snap `core26`, `lxd` (+ 6 LXD containers), `snapd`.

### More desktop apps on this machine (non-Flatpak)

- **Browsers / web**: Firefox, Google Chrome, Helium (default), Chromium, Zen, Ladybird, Orion (Beta), qutebrowser, GNOME Web (Epiphany), WebTorrent
- **Editors & IDEs**: Visual Studio Code, VSCodium, VSCodium Insiders, Zed / Zed Preview, Delta, JetBrains Toolbox (CLion 2025.2.4, IntelliJ IDEA Ultimate 2025.2.3, Rider 2025.2.4, WebStorm 2025.3.2, Android Studio Rabbit 1 2026.2.1, Fleet), Neovim, Warp terminal, Ghostty, kitty, GNOME Terminal
- **Development & netlab**: Docker + Docker Desktop, GitKraken, Figma desktop, GNS3 (with dynamips/ubridge/vpcs), Wireshark, QEMU, virt-manager, GNOME Boxes, Ansible suite, Postman, Bruno
- **Productivity / office**: LibreOffice (Writer, Impress), ONLYOFFICE, Zathura, Foliate, Logseq, Planify, Schedule, Focus Timer, Notorious, Planify, RustDesk? (not installed), Albert launcher, Vicinae, Noctalia, Crystal Dock, Quickshell
- **Media & creative**: mpv, VLC, GNOME Showtime, Loupe, GIMP, OBS Studio, kdenlive, Ardour, Zrythm, Reaper, Bitwig Studio, Blanket, Audacity project files (`~/Documents/Audacity4`)
- **System / utilities**: btop, Htop, fastfetch, GParted, Files (Nautilus), KDE Connect (+ SMS), Passwords and Keys (Seahorse), Volume Control (pavucontrol), dconf Editor, ICC Profile Installer, Color Picker, Kvantum Manager, lxappearance, nwg-look, Qt5 Settings, IBus Preferences, Zenity, Tecla, Handy, Kanri
- **Games / launchers**: Steam (Deadlock, Undertale, HYPERFIGHT, Proton 9.0 + Steam Linux Runtimes 1.0/2.0/3.0), Lutris, Ricochlime
- **Other flatpak-suite apps**: see the 56-item Flatpak list above (Anki, Zotero, Obsidian, Telegram, Postman, OBS, Kdenlive, GIMP, Ardour, Zrythm, Bitwig, Reaper, ONLYOFFICE, Logseq, Protégé, Gaphor-adjacent tooling, FileZilla, Bruno, Flatseal, QDirStat, Mission Center, Headlamp, Alpaca, Pods, NewsFlash, Foliate, Alexandria, Arianna, Fragments-like readers, etc.)

### Selected CLI utilities installed

`bat`, `fd`, `fzf`, `zoxide`, `starship`, `jq`, `task`, `toggl`, `tesseract`, `sqlite3`, `psql`, `redis-cli`, `ffmpeg`, `magick`/`convert`, `pandoc`, `typst`, `rclone`, `yt-dlp`, `bw`, `keepassxc`, `ansible*`, `kubectl`, `k3s`, `helm`, `qemu-system-x86_64`, `tshark`/`tcpdump`/`nmap`, `gcc`/`clangd`, `java`/`javac`, `node`/`npm`/`yarn`/`pnpm`/`bun`/`deno`, `python3`/`uv`, `rustc`/`cargo`, `go`, `flutter`/`dart`, `gh`, `niri`, `waybar`, `mako`, `fuzzel`/`rofi`/`wofi`, `albert`, `crystal-dock`, plus `~/.local/bin` tools (uv/uvx, hf, gcalcli, gns3, tele, hba, pi, codex, rclone, yt-dlp, kitten, bw, …).

---

## 5. Shell & CLI

- `~/.zshrc` → `.dotfiles/.zshrc`; plugins from `$PLUGINS`: `zsh-autosuggestions`, `zsh-syntax-highlighting`; `starship init zsh`, `zoxide init zsh`, `fzf --zsh`, Ghostty shell integration.
- Prompt: `~/.config/starship.toml` (symlink).
- History: `~/.zsh_history` (~940 KB), `~/.bash_history`; aliases/functions live in `.zshrc` + `.bash_profile`.
- Useful binaries in `~/.local/bin`: `tele`, `hba`, `pi`, `codex`, `uv`, `uvx`, `rclone`, `yt-dlp`, `kitten`, `dock`, `herod`, `niri-shot`, `gns3`, `bw`, `gcalcli`.
- Cargo tools (`~/.cargo/bin`): `xremap`, `oxdraw`, `auto-uml`, `windowtolayer`.
- Languages/toolchains: Rust (rustup), Go, Flutter (fvm), Dart, Node/nvm/yarn/pnpm/bun, Python/uv, Typst, Lean/elan, .NET.
- Git identity: `Gleb Kiva <feironox5@gmail.com>`; `gh` logged in as `FeironoX5`.
- Dotfile snippets/scripts of note: `scripts/vpn*.bash`, `scripts/ai-sidebar.bash`, `scripts/control_center.sh`, `scripts/niri_switch.sh`, `scripts/wallpaper-launcher.sh`, `scripts/setup-mcp-secrets.sh`, `scripts/connect-itmo-wifi.sh`, `scripts/lid_moan_event.bash`.

---

## 6. Fonts — `~/.local/share/fonts` (118 files, 57 MB, private repo `FeironoX5/fonts`)

Families (user-installed):
Antract · Bim · Bitter (full family + variable) · BLOCKY CIRCLE · CHEKHOV · curochka · Dark Deco · Dealerplate · Dealerplate California · Exile · Fast OpenDyslexic · Fast_Mono · Fast_Sans · Fast_Sans-Dotted · Fast_Serif · Fet · Font Awesome 5 Free · Font Awesome 6 Brands / Free / Free Solid · Gibb Sans · Gnocchi · Gogh · Ioskeley Mono · JetBrains Mono · JetBrains Mono NL · Lato · Perspective · ping pong · POPS · remixicon · SF Pro · Shotek.

Restore: clone `FeironoX5/fonts` (private) to `~/.local/share/fonts` and `fc-cache -f`.

---

## 7. Input remapping — keyd (system) + xremap (user)

Two remappers split the devices:
- **keyd** owns all keyboards except `1234:5678` (virtual) and `046d:404d` (Logitech K400 Plus, left to xremap).
  Config `/etc/keyd/default.conf` (copy in `system/keyd/default.conf`): `capslock = layer(alt)`, `rightalt = layer(control)`, `[alt] leftshift = f12`.
- **xremap** (cargo `xremap 0.14.18`, user unit `~/.config/systemd/user/xremap.service`, `--ignore "AT Translated Set 2 keyboard"`, `PassEnvironment=NIRI_SOCKET`):
  - Logitech K400 Plus only: `CapsLock→Alt_L`, `Alt_R→Ctrl_R`, `Alt-Esc→F12`
  - Zen Browser (`app.zen_browser.zen`): `C-j/k` page down/up, `C-l/h` tab next/prev
  - Helium: `Alt-1..4`, `Alt-a/d` back/forward, `Alt-j/k` new tab/address bar, `Alt-w/s/space`, `C-j/k` scroll, `C-l/h` page, etc.
  - Obsidian (`md.obsidian.Obsidian`): `C-j/k/l/h` arrows + page
  - Whisp (`io.github.tanaybhomia.Whisp`): `Alt-j/l/h` note nav, `Alt-Backspace` delete
  - udev: `/etc/udev/rules.d/99-uinput.rules` (`uinput`, group `input`, mode 0660), user in `input`.

---

## 8. Helium bookmarks

From `~/.config/net.imput.helium/Default/Bookmarks` (28 URLs):

- [digma shit](http://192.168.0.1/index.html)
- **os-course**
  - **step1**
    - [xv6-riscv/doc/lab/intro.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/intro.md)
    - [xv6-riscv/doc/lab/halt.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/halt.md)
  - **step2**
    - [xv6-riscv/doc/lab/backtrace.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/backtrace.md)
    - [xv6-riscv/doc/lab/allocproc.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/allocproc.md)
    - [xv6-riscv/doc/lab/shebang.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/shebang.md)
  - **step3**
    - [xv6-riscv/doc/lab/flamegraph.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/flamegraph.md)
    - [xv6-riscv/doc/lab/shmem.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/shmem.md)
    - [xv6-riscv/doc/lab/cow.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/cow.md)
    - [xv6-riscv/doc/lab/thread.md at main · secs-dev/xv6-riscv](https://github.com/secs-dev/xv6-riscv/blob/main/doc/lab/thread.md)
  - [ОС 2026 Задания - Google Документы](https://docs.google.com/document/d/1XK15oEpDVSXxsTsQdjMPBlIPnICbZZbvhxeGsaQ8RIE/edit?tab=t.dy7es1jzblv8)
  - [FeironoX5/xv6-riscv: Repository for the ITMO CSE OS course. Student: P3408 (course retake) Gleb Kiva.](https://github.com/FeironoX5/xv6-riscv)
  - [xv6: a simple, Unix-like teaching operating system](file:///home/glebkiva/Projects/itmo/operational-systems/xv6-riscv/books/book-riscv-rev3.pdf)
  - [WEB xv6: a simple, Unix-like teaching operating system](https://mit-pdos.github.io/xv6-riscv-book/unix.html)
  - **рубеж**
    - **разборы столлингс**
      - [Excalidraw Whiteboard](https://excalidraw.com/)
      - [RUBKA OS MT - YouTube](https://www.youtube.com/watch?v=ABDjmwFozXg)
      - [Reshenia_-_Rubezhka_OS_-_podgotovka_Nikita_Fedorov.pdf](file:///home/glebkiva/.var/app/org.telegram.desktop/data/TelegramDesktop/tdata/temp_data/ChatExport_2026-12-11/chats/chat_562951606110895/topic_169182/files/Reshenia_-_Rubezhka_OS_-_podgotovka_Nikita_Fedorov.pdf)
      - [прорешенный_вариант_рубежки_по_ОС.pdf](file:///home/glebkiva/.var/app/org.telegram.desktop/data/TelegramDesktop/tdata/temp_data/ChatExport_2026-12-11/chats/chat_562951606110895/topic_169182/files/%D0%BF%D1%80%D0%BE%D1%80%D0%B5%D1%88%D0%B5%D0%BD%D0%BD%D1%8B%D0%B9_%D0%B2%D0%B0%D1%80%D0%B8%D0%B0%D0%BD%D1%82_%D1%80%D1%83%D0%B1%D0%B5%D0%B6%D0%BA%D0%B8_%D0%BF%D0%BE_%D0%9E%D0%A1.pdf)
      - [Решения_Столлингс_Задачи_Егор_Кривоносов_odt.pdf](file:///home/glebkiva/.var/app/org.telegram.desktop/data/TelegramDesktop/tdata/temp_data/ChatExport_2026-12-11/chats/chat_562951606110895/topic_169182/files/%D0%A0%D0%B5%D1%88%D0%B5%D0%BD%D0%B8%D1%8F_%D0%A1%D1%82%D0%BE%D0%BB%D0%BB%D0%B8%D0%BD%D0%B3%D1%81_%D0%97%D0%B0%D0%B4%D0%B0%D1%87%D0%B8_%D0%95%D0%B3%D0%BE%D1%80_%D0%9A%D1%80%D0%B8%D0%B2%D0%BE%D0%BD%D0%BE%D1%81%D0%BE%D0%B2_odt.pdf)
- **economics**
  - [212 issues | – JetBrains YouTrack](https://economics.youtrack.cloud/issues)
- **ПВС**
  - [Инфо - Проектирование вычислительных систем (лаб) - 4 курс - осень 2026.docx - Google Документы](https://docs.google.com/document/d/17X40grZCmoVf6FO7R92aaQh1B4yx6O6W/edit)
- **reading list**
  - [Recommendations | Confessions of a Code Addict](https://blog.codingconfessions.com/recommendations)
- [Strudel REPL](https://strudel.cc/)
- [Избранное](https://ilyabirman.ru/meanwhile/selected/)
- [Blog — Dinamo Typefaces](https://abcdinamo.com/news)
- [Widgetbook | How to build a custom design system in Flutter 2026](https://www.widgetbook.io/blog/custom-design-system)
- [Приложения - 01.12.2026 — челлендж Design 30 Club](https://www.design30.club/ru/challenge/apps-2026-12-01)
- [(167) Discord | #showcase | Pond](https://discord.com/channels/1515067999663427584/1568059294887444500)

---

## 9. Private companion repositories (GitHub `FeironoX5`)

- `fonts` (private) — `~/.local/share/fonts`
- `zotero` (private) — `~/Zotero`
- `space` (private) — `~/Notes/Obsidian/space/space` (git-annex; large PDFs are not in git objects — keep the annex copies separately)
- `Personal`, `study-notes` — Obsidian vaults
- Project repos: `dock`, `dopamine_test`, `dopamine_tracker`, `memoryjar`, `itmo-computer-vision`, `itmo-virt`, `flow-flutter`, `cycles`, `borel`, `liftedspec`, `netop`, `compass-calendar`, `compass-calendar-docs`, `clearly-browser-extension`

Secrets are intentionally excluded (`.gitignore`): `~/.config/secrets/`, SSH private keys, passwords DB, browser login DBs, keyrings. Keep the encrypted bundle off-disk.
