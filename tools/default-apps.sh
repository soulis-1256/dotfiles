#!/usr/bin/env bash
# Seed the same file types as Dux Settings, plus animated PNG.
set -euo pipefail
umask 077

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
mimeapps="$config_dir/mimeapps.list"
mkdir -p "$config_dir"

# Querying xdg-mime would also return implicit fallbacks, such as a browser
# for PNGs. Only explicit defaults should prevent setting a preference.
configured=""
if [[ -f "$mimeapps" ]]; then
    configured="$(awk -F= '
        /^[[:space:]]*\[/ { defaults = ($0 ~ /^[[:space:]]*\[Default Applications\][[:space:]]*$/) }
        defaults && NF > 1 { gsub(/[[:space:]]/, "", $1); print $1 }
    ' "$mimeapps")"
fi

set_missing_defaults() {
    local executable=$1 desktop_id=$2 mime
    shift 2
    command -v "$executable" >/dev/null || return 0

    local -a missing=()
    for mime in "$@"; do
        if ! grep -Fxq "$mime" <<< "$configured"; then
            missing+=("$mime")
        fi
    done
    if ((${#missing[@]})); then
        xdg-mime default "$desktop_id" "${missing[@]}"
    fi
}

set_missing_defaults loupe org.gnome.Loupe.desktop \
    image/png image/jpeg image/gif image/bmp image/webp image/avif \
    image/svg+xml image/tiff image/heic image/heif image/jxl image/apng
set_missing_defaults vlc vlc.desktop \
    video/mp4 video/x-matroska video/webm video/avi video/mpeg video/quicktime video/x-msvideo
set_missing_defaults zeditor dev.zed.Zed.desktop \
    text/plain text/markdown application/x-zerosize text/x-c++src text/x-csrc \
    text/x-python text/x-shellscript application/json
