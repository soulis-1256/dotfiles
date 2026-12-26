#!/usr/bin/env bash
#
# Dotfiles Deployment & Stow Manager
# Supports automatic chassis detection (desktop vs laptop), display detection, dry-run testing, and backups.
#

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${HOME}"

# ANSI Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

DRY_RUN=false
UNSTOW=false
BACKUP=true
GREETER=false
SKIP_OO7_PAM=false
PROFILE=""

print_header() {
    echo -e "${BOLD}${BLUE}=== Dotfiles Deployment Manager ===${NC}"
}

usage() {
    cat << EOF
Usage: ./install.sh [OPTIONS]

Options:
    -n, --dry-run        Simulate deployment and test for conflicts (no changes made)
    -p, --profile NAME   Force a specific profile: 'desktop', 'laptop', or 'common'
    -D, --unstow         Remove symlinks created by Stow
    --greeter            Configure Dux on Hyprland at boot and sync the login theme
    --skip-oo7-pam       Do not configure pam_oo7.so in /etc/pam.d/{greetd,login,passwd}
    --no-backup          Fail on existing files instead of backing them up
    -h, --help           Show this help message

Examples:
    ./install.sh --dry-run          # Test what would be linked on this machine
    ./install.sh                    # Auto-detect hardware and deploy symlinks
    ./install.sh --profile laptop   # Force laptop profile deployment
EOF
    exit "${1:-0}"
}

# Parse CLI flags
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -p|--profile)
            case "${2:-}" in
                common|desktop|laptop) PROFILE="$2" ;;
                *) echo "Expected profile common, desktop or laptop" >&2; exit 2 ;;
            esac
            shift 2
            ;;
        -D|--unstow)
            UNSTOW=true
            shift
            ;;
        --greeter)
            GREETER=true
            shift
            ;;
        --skip-oo7-pam)
            SKIP_OO7_PAM=true
            shift
            ;;
        --no-backup)
            BACKUP=false
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            usage 2 >&2
            ;;
    esac
done

# Detect connected display ports
get_connected_monitors() {
    local ports=()
    for status_file in /sys/class/drm/card*-*/status; do
        if [[ -f "$status_file" ]] && grep -q "^connected$" "$status_file" 2>/dev/null; then
            local port
            port="$(basename "$(dirname "$status_file")" | sed 's/card[0-9]*-//')"
            ports+=("$port")
        fi
    done
    echo "${ports[@]}"
}

# Detect chassis / hardware type if not explicitly set
detect_profile() {
    if [[ -n "$PROFILE" ]]; then
        echo "$PROFILE"
        return
    fi

    # Check 1: hostnamectl chassis
    if command -v hostnamectl &>/dev/null; then
        local chassis
        chassis="$(hostnamectl chassis 2>/dev/null || true)"
        if [[ "$chassis" == "laptop" || "$chassis" == "notebook" || "$chassis" == "convertible" ]]; then
            echo "laptop"
            return
        fi
    fi

    # Check 2: internal eDP panel in sysfs
    if compgen -G "/sys/class/drm/*-eDP-*" > /dev/null; then
        echo "laptop"
        return
    fi

    # Check 3: Battery existence
    if compgen -G "/sys/class/power_supply/BAT*" > /dev/null; then
        echo "laptop"
        return
    fi

    echo "desktop"
}

check_prerequisites() {
    if [[ "$GREETER" == true ]]; then
        if [[ "$UNSTOW" == true ]]; then
            echo "--greeter cannot be combined with --unstow" >&2
            exit 2
        fi
        if ! command -v dms-greeter >/dev/null || ! command -v greetd >/dev/null; then
            echo "Install greetd and dux-greeter-bin before using --greeter." >&2
            exit 1
        fi
        if ! command -v sudo >/dev/null; then
            echo "--greeter requires sudo for Dux setup and theme sync." >&2
            exit 1
        fi
    fi
    if ! command -v stow &>/dev/null; then
        echo -e "${RED}Error: GNU Stow is not installed.${NC}"
        echo -e "Install it using: ${BOLD}sudo pacman -S stow${NC}"
        exit 1
    fi
}

# Stow plans everything before it writes, but our backups happen outside Stow.
# If a move or the real deployment fails, restore originals to empty slots only.
backup_dir=""
backed_up=()
restore_backups() {
    local rel target
    for rel in "${backed_up[@]}"; do
        target="$TARGET_DIR/$rel"
        [[ -f "$backup_dir/$rel" ]] || continue
        if [[ ! -e "$target" && ! -L "$target" ]] && mv -nT -- "$backup_dir/$rel" "$target" && [[ ! -e "$backup_dir/$rel" ]]; then
            echo "[Restored] $target" >&2
        else
            echo "[Backup] Check $backup_dir/$rel before restoring it manually" >&2
        fi
    done
}

# --adopt is ONLY used in simulation. It lets Stow plan past files we can
# back up while still detecting conflicting links, packages and directories.
# Match the plan against actual package files so ignored files stay untouched.
backup_conflicts() {
    local plan=$'\n'"$1" pkg item rel target
    shift
    for pkg in "$@"; do
        while IFS= read -r -d '' item; do
            rel="${item#"$pkg/"}"
            target="$TARGET_DIR/$rel"
            [[ ! -L "$target" && -e "$target" ]] || continue
            [[ "$plan" == *$'\n'"MV: $rel -> "* ]] || continue
            if [[ ! -f "$target" || "$(realpath "$target")" == "$DOTFILES_DIR/"* ]]; then
                echo "Refusing to move $target" >&2
                return 1
            fi
            if [[ "$DRY_RUN" == true ]]; then
                echo -e "${YELLOW}[Backup Preview]${NC} $target"
                continue
            fi
            if [[ -z "$backup_dir" ]]; then
                backup_dir="$(mktemp -d "$TARGET_DIR/.config_backup_$(date +%Y%m%d_%H%M%S)_XXXXXX")"
            fi
            mkdir -p "$backup_dir/$(dirname "$rel")"
            backed_up+=("$rel")
            mv -T -- "$target" "$backup_dir/$rel"
            echo -e "${GREEN}[Backup]${NC} Moved $target -> $backup_dir/$rel"
        done < <(find "$pkg" \( -type f -o -type l \) -print0)
    done
}

# Compute an idempotent line-level pam_oo7.so update for a PAM file.
# Prints the updated content to stdout and returns 0 if changed, 1 if unchanged.
render_oo7_pam_file() {
    local service="$1"
    local src="$2"
    local tmp
    tmp="$(mktemp)"

    awk -v svc="$service" '
        function has_line(re) {
            for (i = 1; i <= n; i++) if (lines[i] ~ re) return 1
            return 0
        }
        { lines[++n] = $0 }
        END {
            need_auth = (svc == "greetd" || svc == "login") && !has_line("^-?auth[[:space:]]+.*pam_oo7\\.so")
            need_sess = (svc == "greetd" || svc == "login") && !has_line("^-?session[[:space:]]+.*pam_oo7\\.so")
            need_pass = (svc == "login" || svc == "passwd") && !has_line("^-?password[[:space:]]+.*pam_oo7\\.so")
            if (!need_auth && !need_sess && !need_pass) exit 1

            for (i = 1; i <= n; i++) {
                print lines[i]
                if (need_auth && lines[i] ~ /^[[:space:]]*auth[[:space:]]+include[[:space:]]+system-local-login([[:space:]]|$)/) {
                    print "-auth      optional     pam_oo7.so"
                    need_auth = 0
                } else if (need_sess && lines[i] ~ /^[[:space:]]*session[[:space:]]+include[[:space:]]+system-local-login([[:space:]]|$)/) {
                    print "-session   optional     pam_oo7.so auto_start"
                    need_sess = 0
                } else if (need_pass && svc == "login" && lines[i] ~ /^[[:space:]]*password[[:space:]]+include[[:space:]]+system-local-login([[:space:]]|$)/) {
                    print "-password  optional     pam_oo7.so"
                    need_pass = 0
                } else if (need_pass && svc == "passwd" && lines[i] ~ /^[[:space:]]*password[[:space:]]+include[[:space:]]+system-auth([[:space:]]|$)/) {
                    print "-password\toptional\tpam_oo7.so"
                    need_pass = 0
                }
            }
            if (need_auth || need_sess || need_pass) exit 2
        }
    ' "$src" > "$tmp"
    local rc=$?
    if [[ "$rc" -eq 0 ]]; then
        cat "$tmp"
    fi
    rm -f "$tmp"
    return "$rc"
}

configure_oo7_pam() {
    local pam_dir="${OO7_PAM_DIR:-/etc/pam.d}"
    local pam_module="${OO7_PAM_MODULE:-/usr/lib/security/pam_oo7.so}"
    local use_sudo=true
    [[ -n "${OO7_PAM_DIR:-}" ]] && use_sudo=false

    if [[ ! -f "$pam_module" ]]; then
        echo -e "${YELLOW}[Warning]${NC} $pam_module not found; skipping oo7 PAM setup. Install oo7 so Brave/Chromium do not hang on a locked keyring." >&2
        return 0
    fi

    local stage_dir=""
    local services=(greetd login passwd)
    local to_update=()
    local svc src rendered rc

    for svc in "${services[@]}"; do
        src="$pam_dir/$svc"
        [[ -f "$src" ]] || continue
        set +e
        rendered="$(render_oo7_pam_file "$svc" "$src")"
        rc=$?
        set -e
        if [[ "$rc" -eq 0 ]]; then
            if [[ "$DRY_RUN" == true ]]; then
                echo -e "${YELLOW}[oo7 PAM Preview]${NC} Would add pam_oo7.so to $src"
                continue
            fi
            if [[ -z "$stage_dir" ]]; then
                stage_dir="$(mktemp -d)"
                mkdir -p "$stage_dir/backup" "$stage_dir/new"
            fi
            cp -a "$src" "$stage_dir/backup/$svc"
            printf '%s\n' "$rendered" > "$stage_dir/new/$svc"
            to_update+=("$svc")
        elif [[ "$rc" -eq 2 ]]; then
            echo -e "${YELLOW}[Warning]${NC} Could not find expected include lines in $src; leaving it unchanged." >&2
        fi
    done

    if [[ "${#to_update[@]}" -eq 0 ]]; then
        return 0
    fi

    if [[ "$use_sudo" == true ]] && ! command -v sudo >/dev/null; then
        echo -e "${YELLOW}[Warning]${NC} sudo is not available; skipping oo7 PAM setup for: ${to_update[*]}" >&2
        rm -rf "$stage_dir"
        return 0
    fi

    local sudo_cmd=()
    [[ "$use_sudo" == true ]] && sudo_cmd=(sudo)

    echo "[oo7 PAM] Adding pam_oo7.so to: ${to_update[*]}"
    for svc in "${to_update[@]}"; do
        "${sudo_cmd[@]}" install -m 644 "$stage_dir/new/$svc" "$pam_dir/$svc"
    done

    # Validate greetd and login when running against the real /etc/pam.d.
    if [[ "$use_sudo" == true ]] && command -v dms >/dev/null; then
        local valid=true
        for svc in "${to_update[@]}"; do
            if [[ "$svc" == "greetd" || "$svc" == "login" ]]; then
                if ! dms auth validate --service "$svc" >/dev/null 2>&1; then
                    echo -e "${RED}[Error]${NC} PAM validation failed for $svc; rolling back changes." >&2
                    valid=false
                    break
                fi
            fi
        done
        if [[ "$valid" == false ]]; then
            for svc in "${to_update[@]}"; do
                "${sudo_cmd[@]}" install -m 644 "$stage_dir/backup/$svc" "$pam_dir/$svc" || {
                    echo -e "${RED}[Error]${NC} Failed to restore $pam_dir/$svc from $stage_dir/backup/$svc" >&2
                    return 1
                }
            done
            rm -rf "$stage_dir"
            return 1
        fi
    fi

    rm -rf "$stage_dir"
    echo "[oo7 PAM] Configured and validated. Keyring auto-unlock applies on next login."
}

# Enforce Dux night mode defaults in ~/.local/state/dms/session.json.
# Dux 2.x stores night mode in SessionData (session.json) rather than settings.json,
# and session.json also holds noisy per-machine runtime state we do not want in Git.
configure_dms_night_mode() {
    local session_file="$TARGET_DIR/.local/state/dms/session.json"
    local target_temp=5800

    if ! command -v python3 >/dev/null 2>&1; then
        echo -e "${YELLOW}[Warning]${NC} python3 not found; skipping Dux night mode enforcement in $session_file." >&2
        return 0
    fi

    local status=0
    python3 - "$session_file" "$target_temp" "$DRY_RUN" <<'PY' || status=$?
import json, os, sys, tempfile

path, temp_str, dry_run_str = sys.argv[1], sys.argv[2], sys.argv[3]
target_temp = int(temp_str)
dry_run = (dry_run_str == "true")

data = {}
existed = os.path.exists(path)
if existed:
    try:
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read().strip()
        if raw:
            parsed = json.loads(raw)
            if not isinstance(parsed, dict):
                print(f"[Warning] {path} is not a JSON object; leaving it unchanged.", file=sys.stderr)
                sys.exit(2)
            data = parsed
    except Exception as exc:
        print(f"[Warning] Could not parse {path} ({exc}); leaving it unchanged.", file=sys.stderr)
        sys.exit(2)

if data.get("nightModeEnabled") is True and data.get("nightModeTemperature") == target_temp:
    sys.exit(1)

if dry_run:
    sys.exit(0)

data["nightModeEnabled"] = True
data["nightModeTemperature"] = target_temp
if not existed and "configVersion" not in data:
    data["configVersion"] = 8

parent = os.path.dirname(path)
os.makedirs(parent, exist_ok=True)
mode = (os.stat(path).st_mode & 0o777) if existed else 0o644
fd, tmp_path = tempfile.mkstemp(prefix=".session.json.", dir=parent)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.chmod(tmp_path, mode)
    os.replace(tmp_path, path)
except Exception:
    try:
        os.unlink(tmp_path)
    except OSError:
        pass
    raise
PY

    if [[ "$status" -eq 0 ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo -e "${YELLOW}[Dux Night Mode Preview]${NC} Would enforce nightModeEnabled=true, nightModeTemperature=${target_temp} in $session_file"
        else
            echo "[Dux Night Mode] Enforced nightModeEnabled=true, nightModeTemperature=${target_temp}K in $session_file."
            if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v dms >/dev/null 2>&1; then
                dms ipc call night setTargetTemp "$target_temp" >/dev/null 2>&1 || true
                dms ipc call night enable >/dev/null 2>&1 || true
            fi
        fi
    fi
}

# hyprctl needs HYPRLAND_INSTANCE_SIGNATURE; it is unset over SSH and on a TTY.
hyprctl_reload() {
    if ! command -v hyprctl &>/dev/null; then
        return 0
    fi

    local runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    local sig="${HYPRLAND_INSTANCE_SIGNATURE:-}"

    if [[ -z "$sig" && -d "${runtime}/hypr" ]]; then
        local newest
        newest="$(ls -1dt "${runtime}"/hypr/*/ 2>/dev/null | head -n1 || true)"
        [[ -n "$newest" ]] && sig="$(basename "$newest")"
    fi

    if [[ -z "$sig" ]]; then
        echo -e "${YELLOW}Hyprland is not running; skipped reload.${NC}"
        return 0
    fi

    echo -e "${BLUE}Reloading Hyprland configuration...${NC}"
    XDG_RUNTIME_DIR="$runtime" HYPRLAND_INSTANCE_SIGNATURE="$sig" hyprctl reload >/dev/null || true
}

main() {
    print_header
    check_prerequisites

    local detected_profile
    detected_profile="$(detect_profile)"

    local connected_displays
    connected_displays="$(get_connected_monitors)"
    local display_count
    display_count="$(echo "$connected_displays" | wc -w)"

    echo -e "${BOLD}Hardware Chassis:${NC}    ${GREEN}${detected_profile}${NC}"
    echo -e "${BOLD}Connected Displays:${NC}  ${CYAN}${display_count}${NC} (${connected_displays:-none})"
    echo -e "${BOLD}Dotfiles Path:${NC}       ${DOTFILES_DIR}"
    echo -e "${BOLD}Target Home:${NC}         ${TARGET_DIR}"

    local packages=("common")
    if [[ "$detected_profile" == "desktop" ]]; then
        packages+=("desktop")
    elif [[ "$detected_profile" == "laptop" ]]; then
        packages+=("laptop")
    fi

    cd "$DOTFILES_DIR"
    # Keep ~/.config/hypr a real directory, including across profile changes.
    local stow_flags=(--no-folding --ignore='[.]so$' -t "$TARGET_DIR")
    if [[ "$UNSTOW" == true ]]; then
        echo -e "\n${YELLOW}Unstowing packages:${NC} ${packages[*]}"
        if [[ "$DRY_RUN" == true ]]; then
            stow_flags+=(--simulate)
        fi
        stow "${stow_flags[@]}" -D -v "${packages[@]}"
        return
    fi

    echo -e "\n${BOLD}Packages to deploy:${NC}   ${packages[*]}"
    if [[ ! -s "$TARGET_DIR/.config/hypr/dms/outputs.lua" ]]; then
        echo "[Displays] No saved modes. Set refresh rates and orientation in Dux display settings."
    fi
    if [[ "$GREETER" == true ]]; then
        echo "[Greeter] Will configure Dux at boot and sync your login theme using sudo."
    elif ! grep -Eq '^[[:space:]]*command[[:space:]]*=.*dms-greeter' /etc/greetd/config.toml 2>/dev/null ||
         ! systemctl is-enabled --quiet greetd.service 2>/dev/null; then
        echo "[Greeter] Dux login screen is not configured for boot. See README.md or run ./install.sh --greeter."
    fi
    if [[ "$BACKUP" == true ]]; then
        local plan
        if ! plan="$(stow "${stow_flags[@]}" --simulate --adopt -v "${packages[@]}" 2>&1)"; then
            echo "Stow simulation failed before backup. No changes made." >&2
            printf '%s\n' "$plan" >&2
            return 1
        fi
        trap restore_backups EXIT
        backup_conflicts "$plan" "${packages[@]}"
    elif [[ "$DRY_RUN" == true ]]; then
        stow "${stow_flags[@]}" --simulate "${packages[@]}"
    fi

    if [[ "$DRY_RUN" == true ]]; then
        configure_dms_night_mode
        if [[ "$SKIP_OO7_PAM" == false ]]; then
            configure_oo7_pam
        fi
        echo -e "\n${YELLOW}>>> DRY-RUN COMPLETE (No files were modified) <<<${NC}"
        return
    fi

    stow "${stow_flags[@]}" -v "${packages[@]}"
    trap - EXIT

    configure_dms_night_mode

    if ! "$DOTFILES_DIR/tools/default-apps.sh"; then
        echo "[Warning] Could not set default apps. Check xdg-utils and rerun ./tools/default-apps.sh." >&2
    fi

    # Stow leaves the retired config.fish link behind on upgrades. Only
    # replace our own dangling link, preserving any local file or other link.
    local fish_config="$TARGET_DIR/.config/fish/config.fish"
    if [[ -L "$fish_config" && ! -e "$fish_config" &&
          "$(realpath -m -- "$fish_config")" == "$DOTFILES_DIR/common/.config/fish/config.fish" ]]; then
        unlink "$fish_config"
        if [[ -f /etc/skel/.config/fish/config.fish ]]; then
            cp /etc/skel/.config/fish/config.fish "$fish_config"
        fi
    fi

    # Build once now so extraction and patch warnings reach the terminal.
    # ExecStartPre reuses the result and rebuilds it after Dux upgrades.
    if [[ -x /usr/bin/dms ]]; then
        local shell_dir="$TARGET_DIR/.local/share/dms-shell/patched"
        if ! command -v patch >/dev/null; then
            echo "[Warning] Install the patch package to enable Dux customizations." >&2
        elif ! "$TARGET_DIR/.local/bin/dms-patch-shell"; then
            echo "[Warning] Dux shell preparation failed. Check the errors above before logging out." >&2
        elif ! grep -q 'id: launcherFooter' "$shell_dir/Modules/AppDrawer/AppDrawerPopout.qml"; then
            echo "[Warning] The custom launcher footer is missing. Run ./tests/dms.sh to check patch compatibility." >&2
        else
            echo "[Dux] Custom launcher prepared for the next Dux service start."
        fi
    fi

    # Reload the new drop-in before enabling Dux for Hyprland sessions.
    if command -v systemctl &>/dev/null; then
        systemctl --user daemon-reload || echo "[Warning] Failed to reload user services." >&2
        if ! dms systemd enable --compositor hyprland; then
            echo "[Warning] Dux startup setup failed. Retry dms systemd enable --compositor hyprland." >&2
        fi
        systemctl --user list-unit-files oo7-daemon.service &>/dev/null && systemctl --user enable oo7-daemon.service >/dev/null 2>&1 || true
        systemctl --user list-unit-files gamepad-clock.service &>/dev/null && systemctl --user enable gamepad-clock.service >/dev/null 2>&1 || true
        systemctl --user list-unit-files hyprbars-rebuild.path &>/dev/null && systemctl --user enable --now hyprbars-rebuild.path >/dev/null 2>&1 || true
    fi

    # Build the forked hyprbars plugin when Hyprland headers and build tools are present.
    if [[ "${SKIP_HYPRBARS_BUILD:-false}" != true ]] && [[ -x "$TARGET_DIR/.local/bin/hyprbars-rebuild" ]] && [[ -f /usr/include/hyprland/src/version.h ]]; then
        if ! "$TARGET_DIR/.local/bin/hyprbars-rebuild"; then
            echo "[Warning] hyprbars build failed. Run ~/.local/bin/hyprbars-rebuild after checking build tools." >&2
        fi
    fi

    if [[ "$GREETER" == true ]]; then
        # Run Dux as the desktop user. Limit sudo selection to its two commands.
        DMS_PRIVESC=sudo dms-greeter enable --compositor hyprland
        if ! systemctl is-enabled --quiet greetd.service; then
            sudo systemctl enable greetd.service
        fi
        if ! systemctl is-enabled --quiet greetd.service; then
            echo "greetd is still disabled. Check dms-greeter status before rebooting." >&2
            return 1
        fi
        DMS_PRIVESC=sudo dms-greeter sync
        echo "[Greeter] Run 'dms-greeter status' after your next login so new group permissions apply."
    fi

    if [[ "$SKIP_OO7_PAM" == false ]]; then
        configure_oo7_pam
    elif [[ -f /etc/pam.d/greetd ]] && ! grep -q 'pam_oo7\.so' /etc/pam.d/greetd 2>/dev/null; then
        echo -e "${YELLOW}[Note]${NC} /etc/pam.d/greetd does not reference pam_oo7.so. Your keyring may stay locked and cause Brave/Chromium tabs to time out."
    fi

    echo -e "\n${GREEN}[SUCCESS] Dotfiles deployed successfully for profile '${detected_profile}'.${NC}"
    hyprctl_reload
}

main "$@"
