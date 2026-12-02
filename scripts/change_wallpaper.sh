#!/usr/bin/env bash
set -euo pipefail

# settings
wall_dir="${HOME}/Images/wallpapers"
current=$(cat "${HOME}/.config/wallpaper-last.txt" 2>/dev/null || true)

# apply
apply_wallpaper() {
    local img="$1"
    printf '%s\n' "$img" > "${HOME}/.config/wallpaper-last.txt"

    if [ -f "${HOME}/.config/hypr/hyprlock.conf" ]; then
        local tmp
        tmp=$(mktemp)
        sed "s|^[[:space:]]*path = .*|    path = ${img}|" "${HOME}/.config/hypr/hyprlock.conf" > "$tmp"
        cat "$tmp" > "${HOME}/.config/hypr/hyprlock.conf"
        rm -f "$tmp"
    fi

    if command -v awww >/dev/null 2>&1; then
        pgrep -x awww-daemon >/dev/null 2>&1 || (nohup awww-daemon >/dev/null 2>&1 & sleep 0.3)
        awww img "$img" --transition-type grow --transition-pos 0.5,0.5 --transition-fps 165 --transition-duration 0.6
    else
        pkill -x swaybg || true
        nohup swaybg -o eDP-1 -i "$img" -m fill >/dev/null 2>&1 &
    fi
}

# pick random
selected=$(
    find "$wall_dir" -maxdepth 1 -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \) \
    | grep -Fxv "$current" \
    | shuf -n 1 || true
)

[ -z "$selected" ] && selected=$(find "$wall_dir" -maxdepth 1 -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \) | shuf -n 1 || true)
[ -n "$selected" ] && [ -f "$selected" ] && apply_wallpaper "$selected"
