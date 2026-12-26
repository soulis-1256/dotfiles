#!/usr/bin/env bash
# Integration tests using GNU Stow and disposable home directories.
set -euo pipefail

cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
trap 'echo "Failed at line $LINENO" >&2; tail -20 "$tmp/log" >&2' ERR
mkdir "$tmp/bin" "$tmp/runtime"
export XDG_RUNTIME_DIR="$tmp/runtime"
unset HYPRLAND_INSTANCE_SIGNATURE XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME
# Never contact the real desktop or enable services during tests.
export SKIP_HYPRBARS_BUILD=true
export XDG_CURRENT_DESKTOP=Hyprland
for tool in systemctl hyprctl greetd dms sudo loupe vlc zeditor; do
    printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/$tool"
    chmod +x "$tmp/bin/$tool"
done
cat > "$tmp/bin/dms-greeter" <<'GREETER'
#!/bin/sh
echo "$DMS_PRIVESC $*" >> "$HOME/greeter-actions"
GREETER
chmod +x "$tmp/bin/dms-greeter"
export PATH="$tmp/bin:$PATH"

install_profile() {
    ./install.sh --profile "$profile" "$@" > "$tmp/log" 2>&1
}

expect_failure() {
    if install_profile "$@"; then
        echo "Unexpected success for $profile $*" >&2
        exit 1
    fi
}

for profile in desktop laptop common; do
    export HOME="$tmp/$profile home"
    mkdir -p "$HOME/.config/hypr/dms"
    mkdir -p "$HOME/.config/fish"
    fish_config="$HOME/.config/fish/config.fish"
    mimeapps="$HOME/.config/mimeapps.list"
    if [[ "$profile" == desktop ]]; then
        ln -sr "$PWD/common/.config/fish/config.fish" "$fish_config"
        cat > "$mimeapps" <<'DEFAULTS'
[Default Applications]
text/html=browser.desktop
image/png=custom.desktop;

[Added Associations]
image/jpeg=browser.desktop;
DEFAULTS
        cp "$mimeapps" "$tmp/before"
    elif [[ "$profile" == laptop ]]; then
        echo '# local settings' > "$fish_config"
    fi
    printf 'original\n' > "$HOME/.bashrc"
    printf 'original\n' > "$HOME/.config/hypr/hyprland.lua"
    printf 'local\n' > "$HOME/.config/hypr/dms/input.lua"
    expect_failure --dry-run --no-backup
    expect_failure --no-backup
    install_profile --dry-run
    if [[ "$profile" == desktop ]]; then
        [[ -L "$fish_config" ]]
        cmp "$mimeapps" "$tmp/before"
    else
        [[ ! -e "$mimeapps" ]]
    fi
    [[ ! -e "$HOME/.local/state/dms/session.json" ]]
    grep -q 'Dux Night Mode Preview' "$tmp/log"
    [[ "$(grep -c 'Backup Preview' "$tmp/log")" == 2 ]]
    [[ ! -L "$HOME/.bashrc" && ! -e "$HOME/.profile" ]]
    ! compgen -G "$HOME/.config_backup_*" >/dev/null || exit 1

    install_profile
    [[ -f "$HOME/.local/state/dms/session.json" && ! -L "$HOME/.local/state/dms/session.json" ]]
    python3 - "$HOME/.local/state/dms/session.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["nightModeEnabled"] is True and d["nightModeTemperature"] == 5800, d
PY
    [[ -f "$mimeapps" && ! -L "$mimeapps" ]]
    grep -Fxq 'image/jpeg=org.gnome.Loupe.desktop' "$mimeapps"
    grep -Fxq 'video/mp4=vlc.desktop' "$mimeapps"
    grep -Fxq 'text/plain=dev.zed.Zed.desktop' "$mimeapps"
    if [[ "$profile" == desktop ]]; then
        grep -Fxq 'image/png=custom.desktop;' "$mimeapps"
        grep -Fxq 'text/html=browser.desktop' "$mimeapps"
        grep -Fxq 'image/jpeg=browser.desktop;' "$mimeapps"
    else
        grep -Fxq 'image/png=org.gnome.Loupe.desktop' "$mimeapps"
    fi
    sed -i 's|^text/plain=.*|text/plain=custom.desktop|' "$mimeapps"
    cp "$mimeapps" "$tmp/after"
    backups=("$HOME"/.config_backup_*)
    [[ -d "${backups[0]}" && ${#backups[@]} == 1 ]]
    grep -qx original "${backups[0]}/.bashrc"
    grep -qx original "${backups[0]}/.config/hypr/hyprland.lua"
    grep -qx local "$HOME/.config/hypr/dms/input.lua"
    [[ ! -L "$HOME/.config/hypr" ]]
    [[ "$HOME/.bashrc" -ef common/.bashrc ]]
    [[ "$HOME/.config/fish/conf.d/dotfiles.fish" -ef common/.config/fish/conf.d/dotfiles.fish ]]
    [[ ! -L "$fish_config" ]]
    if [[ "$profile" == laptop ]]; then
        grep -qx '# local settings' "$fish_config"
    elif [[ "$profile" == desktop && -f /etc/skel/.config/fish/config.fish ]]; then
        cmp /etc/skel/.config/fish/config.fish "$fish_config"
    fi
    echo '# installer addition' >> "$fish_config"
    [[ "$HOME/.config/gtk-3.0/gtk.css" -ef common/.config/gtk-3.0/dank-colors.css ]]
    [[ "$HOME/.config/dms/plugins/stackedClock/plugin.json" -ef common/.config/dms/plugins/stackedClock/plugin.json ]]
    [[ "$HOME/.config/dms/patches/01-app-drawer-footer.patch" -ef common/.config/dms/patches/01-app-drawer-footer.patch ]]
    if [[ "$profile" != common ]]; then
        [[ "$HOME/.config/hypr/$profile.lua" -ef "$profile/.config/hypr/$profile.lua" ]]
    fi
    # Verify existing session.json keys are preserved while night mode is enforced.
    cat > "$HOME/.local/state/dms/session.json" <<'SESSION'
{
  "wallpaperPath": "/tmp/wall.png",
  "nightModeEnabled": false,
  "nightModeTemperature": 4500,
  "configVersion": 8
}
SESSION
    install_profile
    python3 - "$HOME/.local/state/dms/session.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["wallpaperPath"] == "/tmp/wall.png", d
assert d["nightModeEnabled"] is True and d["nightModeTemperature"] == 5800, d
PY
    cmp "$mimeapps" "$tmp/after"
    [[ "$(find "$HOME" -maxdepth 1 -name '.config_backup_*' | wc -l)" == 1 ]]
    install_profile --dry-run --unstow
    [[ -L "$HOME/.bashrc" ]]
    install_profile --unstow
    cmp "$mimeapps" "$tmp/after"
    [[ ! -L "$HOME/.bashrc" ]]
    grep -qx '# installer addition' "$fish_config"
    [[ ! -L "$HOME/.config/fish/conf.d/dotfiles.fish" ]]
    grep -qx local "$HOME/.config/hypr/dms/input.lua"
    echo "PASS $profile deployment, repeat run and removal"
done

profile=desktop
export HOME="$tmp/greeter"
export DMS_PRIVESC=run0
mkdir "$HOME"
install_profile --greeter --dry-run
grep -q 'No saved modes' "$tmp/log"
[[ ! -e "$HOME/greeter-actions" ]]
expect_failure --greeter --unstow
install_profile
[[ ! -e "$HOME/greeter-actions" ]]
echo 'local' > "$HOME/.config/hypr/dms/outputs.lua"
cat > "$tmp/bin/systemctl" <<'SYSTEMCTL'
#!/bin/sh
if [ "$1" = is-enabled ]; then test -f "$HOME/greetd-enabled"; fi
SYSTEMCTL
cat > "$tmp/bin/sudo" <<'SUDO'
#!/bin/sh
[ "$*" = "systemctl enable greetd.service" ] || exit 1
echo "sudo $*" >> "$HOME/greeter-actions"
touch "$HOME/greetd-enabled"
SUDO
install_profile --greeter
grep -Fq "'dms-greeter status' after your next login" "$tmp/log"
grep -qx local "$HOME/.config/hypr/dms/outputs.lua"
[[ "$(cat "$HOME/greeter-actions")" == $'sudo enable --compositor hyprland\nsudo systemctl enable greetd.service\nsudo sync' ]]
> "$HOME/greeter-actions"
install_profile --greeter
[[ "$(cat "$HOME/greeter-actions")" == $'sudo enable --compositor hyprland\nsudo sync' ]]
echo "PASS greeter opt-in and local display settings"

export HOME="$tmp/conflict"
mkdir "$HOME"
echo original > "$HOME/.bashrc"
ln -s unrelated "$HOME/.profile"
expect_failure --dry-run
expect_failure
grep -qx original "$HOME/.bashrc"
[[ "$(readlink "$HOME/.profile")" == unrelated ]]
! compgen -G "$HOME/.config_backup_*" >/dev/null || exit 1
echo "PASS conflicts stop deployment before backups"

# Simulate a failure after a successful Stow preflight.
unlink "$HOME/.profile"
export REAL_STOW="$(command -v stow)"
cat > "$tmp/bin/stow" <<'STOW'
#!/usr/bin/env bash
if [[ " $* " == *" --simulate "* ]]; then
    exec "$REAL_STOW" "$@"
fi
[[ ! -e "$HOME/.bashrc" ]] && echo "failure after backup" >&2
exit 1
STOW
chmod +x "$tmp/bin/stow"
expect_failure
grep -q 'failure after backup' "$tmp/log"
grep -qx original "$HOME/.bashrc"
echo "PASS rollback after Stow failure"
