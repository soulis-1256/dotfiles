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
        echo -e "\n${YELLOW}>>> DRY-RUN COMPLETE (No files were modified) <<<${NC}"
        return
    fi

    stow "${stow_flags[@]}" -v "${packages[@]}"
    trap - EXIT

    # Ensure DMS, oo7, and gamepad-clock user services are enabled
    if command -v systemctl &>/dev/null; then
        systemctl --user list-unit-files dms.service &>/dev/null && systemctl --user enable dms.service >/dev/null 2>&1 || true
        systemctl --user list-unit-files oo7-daemon.service &>/dev/null && systemctl --user enable oo7-daemon.service >/dev/null 2>&1 || true
        systemctl --user list-unit-files gamepad-clock.service &>/dev/null && systemctl --user enable gamepad-clock.service >/dev/null 2>&1 || true
    fi

    # Remind about root-owned PAM wiring on fresh installs (install.sh stays rootless)
    if [[ -f /etc/pam.d/greetd ]] && ! grep -q 'pam_oo7\.so' /etc/pam.d/greetd 2>/dev/null; then
        echo -e "${YELLOW}[Note]${NC} /etc/pam.d/greetd does not reference pam_oo7.so yet — see TIPS.md to enable automatic keyring unlock on login."
    fi

    echo -e "\n${GREEN}[SUCCESS] Dotfiles deployed successfully for profile '${detected_profile}'.${NC}"
    hyprctl_reload
}

main "$@"
