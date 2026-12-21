#!/usr/bin/env bash
# Check the installed Dux build without starting the user's shell or services.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_RUNTIME_DIR="$tmp/runtime" QT_QPA_PLATFORM=offscreen
unset DISPLAY WAYLAND_DISPLAY XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME DMS_SHELL_DIR
mkdir -p "$XDG_RUNTIME_DIR" "$HOME/.config/dms"
ln -s "$PWD/common/.config/dms/patches" "$HOME/.config/dms/patches"
ln -s "$PWD/common/.config/dms/plugins" "$HOME/.config/dms/plugins"
dms version
# The Dux settings UI checks literal imports independently of Lua execution.
mkdir -p "$HOME/.config/hypr/dms"
ln -s "$PWD/common/.config/hypr/hyprland.lua" "$HOME/.config/hypr/hyprland.lua"
for fragment in colors cursor input layout outputs; do
    touch "$HOME/.config/hypr/dms/$fragment.lua"
    dms config resolve-include hyprland "$fragment.lua" | grep -q '"included":true'
done
echo "PASS Dux recognizes all five generated Hyprland files"
common/.local/bin/dms-patch-shell
shell="$HOME/.local/share/dms-shell/patched"

# The service deliberately skips incompatible patches. Require all of them here.
for file in common/.config/dms/patches/*.patch; do
    patch --directory="$shell" --dry-run --reverse --force --fuzz=0 -p1 < "$file"
done

cp -r common/.config/dms/plugins "$shell/TestPlugins"
cp tests/Imports.qml "$shell/"
cd "$shell"
mapfile -t changed < <(awk '/^\+\+\+ b\/.*\.qml$/ { print substr($2,3) }' "$HOME"/.config/dms/patches/*.patch)
for file in "${changed[@]}" TestPlugins/*/*.qml; do
    /usr/lib/qt6/qmlcachegen --only-bytecode -o "$tmp/test.qmlc" "$file"
done
timeout 15 qs --path "$shell/Imports.qml"
echo "PASS Dux patches and offscreen component imports"
