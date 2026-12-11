#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
LOCAL_BIN="$HOME/.local/bin"
export PATH="$LOCAL_BIN:$HOME/.cargo/bin:$PATH"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
BACKUP="$STATE_HOME/deyra-shell/backups/$(date +%Y%m%d-%H%M%S)"
INSTALL_DEPS=0
SKIP_DEPS=0
COMPOSITOR=""
BRAND="Deyra Shell Beta"
EDITION="BETA · NIRI / HYPRLAND / MANGO"
source "$ROOT/scripts/deyra-installer-ui"
if ((EUID == 0)); then
    echo "Run the installer as your normal desktop user, without sudo." >&2
    exit 1
fi

usage() {
    cat <<'USAGE'
Usage: ./install.sh [--install-deps | --skip-deps] [--niri | --hyprland | --mango]

  --install-deps  Install missing system dependencies using the distro package manager.
  --skip-deps     Skip the dependency prompt and print the checker command.
USAGE
}

for script in \
    "$ROOT/install.sh" \
    "$ROOT/scripts/deyra-check-dependencies" \
    "$ROOT/scripts/deyra-install-dependencies" \
    "$ROOT/scripts/deyra-install-mango" \
    "$ROOT/scripts/deyra-install-wallpaper-backend" \
    "$ROOT/scripts/deyra-install-icon-fonts" \
    "$ROOT/scripts/deyra-install-ui-fonts" \
    "$ROOT/scripts/deyra-setup-terminal-themes" \
    "$ROOT/scripts/deyra-setup-default-terminal" \
    "$ROOT/scripts/deyra-apply-terminal-bind" \
    "$ROOT/scripts/deyra-terminal" \
    "$ROOT/scripts/deyra-restore-niri-default" \
    "$ROOT/scripts/deyra-apply-windowfx" \
    "$ROOT/scripts/deyra-apply-stationary-wallpaper" \
    "$ROOT/scripts/deyra-apply-terminal-blur" \
    "$ROOT/scripts/deyra-build-wallpaper-gallery" \
    "$ROOT/scripts/deyra-build-core" \
    "$ROOT/scripts/deyra-build-system-status" \
    "$ROOT/scripts/deyra-avatar" \
    "$ROOT/scripts/deyra-layout" \
    "$ROOT/scripts/deyra-bar-settings" \
    "$ROOT/scripts/deyra-bar-stats" \
    "$ROOT/scripts/deyra-wallpaper" \
    "$ROOT/scripts/deyra-refresh" \
    "$ROOT/scripts/deyra-performance-mode" \
    "$ROOT/scripts/deyra-dashboard" \
    "$ROOT/scripts/deyra-launcher" \
    "$ROOT/scripts/deyra-wifi" \
    "$ROOT/scripts/deyra-switcher" \
    "$ROOT/scripts/deyra-lock-screen" \
    "$ROOT/scripts/deyra-update-lockscreen" \
    "$ROOT/scripts/deyra-update-language" \
    "$ROOT/scripts/deyra-update-bar" \
    "$ROOT/scripts/deyra-setup-fastfetch" \
    "$ROOT/scripts/deyra-setup-starship" \
    "$ROOT/scripts/deyra-configure-fastfetch-autostart"; do
    if ! bash -n "$script"; then
        echo "Shell syntax validation failed: $script" >&2
        exit 1
    fi
done

# Compile Python helpers in memory so syntax checks do not leave __pycache__ files.
python3 - "$ROOT/scripts/deyra-integrate-niri.py" "$ROOT/scripts/deyra-system" "$ROOT/scripts/deyra-wallpapers" "$ROOT/scripts/deyra-shell-updater" "$ROOT/scripts/deyra-system-updater" "$ROOT/scripts/deyra-style-importer" "$ROOT/scripts/deyra-compositor" <<'PYCHECK'
from pathlib import Path
import sys

for filename in sys.argv[1:]:
    source = Path(filename).read_text()
    compile(source, filename, "exec")
print("Python helper syntax validation passed.")
PYCHECK

for arg in "$@"; do
    case "$arg" in
        --niri) COMPOSITOR=niri ;;
        --hyprland) COMPOSITOR=hyprland ;;
        --mango) COMPOSITOR=mango ;;
        --install-deps) INSTALL_DEPS=1 ;;
        --skip-deps) SKIP_DEPS=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; usage >&2; exit 2 ;;
    esac
done

installer_banner
if [[ -z "$COMPOSITOR" ]]; then
    default=niri
    if [[ -s "$STATE_HOME/deyra-shell/installed-compositor" && ! -t 0 ]]; then
        read -r default < "$STATE_HOME/deyra-shell/installed-compositor" || default=niri
    elif [[ -n "${MANGO_INSTANCE_SIGNATURE:-}" ]]; then default=mango
    elif [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then default=hyprland
    fi
    [[ "$default" == niri || "$default" == hyprland || "$default" == mango ]] || default=niri
    if [[ -t 0 ]]; then
        printf '   1  Niri      · primary integration\n   2  Hyprland  · beta integration\n   3  MangoWM   · experimental integration\n\n' >&2
        read -r -p "   Select compositor [1/2/3, default $default]: " answer || exit 1
        case "$answer" in
            1|niri) COMPOSITOR=niri ;;
            2|hyprland) COMPOSITOR=hyprland ;;
            3|mango) COMPOSITOR=mango ;;
            "") COMPOSITOR="$default" ;;
            *) echo "Invalid selection." >&2; exit 2 ;;
        esac
    else
        COMPOSITOR="$default"
    fi
fi
export DEYRA_COMPOSITOR="$COMPOSITOR"
if [[ "$COMPOSITOR" == mango ]]; then
    command -v mango >/dev/null && command -v mmsg >/dev/null || { echo "Install MangoWM and mmsg first." >&2; exit 1; }
fi
if [[ "$COMPOSITOR" == hyprland ]]; then
    command -v Hyprland >/dev/null && command -v hyprctl >/dev/null || { echo "Install Hyprland first, then rerun the installer." >&2; exit 1; }
    if [[ ! -s "$CONFIG_HOME/hypr/hyprland.lua" && ! -s "$CONFIG_HOME/hypr/hyprland.conf" ]]; then
        echo "Start Hyprland once to create its default configuration." >&2; exit 1
    fi
fi
# Niri creates a complete example config when it first starts.
# Avoid creating a nearly empty DEYRA-only config before that happens.
EXISTING_NIRI_CONFIG="$CONFIG_HOME/niri/config.kdl"
if [[ "$COMPOSITOR" == niri && ! -s "$EXISTING_NIRI_CONFIG" ]]; then
    echo "No Niri config found at $EXISTING_NIRI_CONFIG." >&2
    echo "Start Niri once to generate its complete default config, then rerun the installer." >&2
    echo "For Niri v26.04, use scripts/deyra-restore-niri-default to recover the full config with DEYRA." >&2
    exit 1
fi

# One in-place progress bar. Percentages mean completed install stages, not elapsed time.
PROGRESS=0
PROGRESS_SPINNER_PID=""
INSTALL_LOG=""

progress_mark() {
    PROGRESS="$1"
    progress_render "$PROGRESS" "$2"
}
progress_stop_spinner() {
    if [[ -n "$PROGRESS_SPINNER_PID" ]]; then
        kill "$PROGRESS_SPINNER_PID" 2>/dev/null || true
        wait "$PROGRESS_SPINNER_PID" 2>/dev/null || true
        PROGRESS_SPINNER_PID=""
    fi
}
progress_run() {
    local percent="$1" label="$2"
    shift 2
    progress_render "$PROGRESS" "$label"
    if [[ -t 2 ]]; then
        (
            local frames=('|' '/' '-' '\') index=0
            while :; do
                progress_render "$PROGRESS" "$label" "${frames[index % ${#frames[@]}]}"
                index=$((index + 1))
                sleep 0.25
            done
        ) &
        PROGRESS_SPINNER_PID=$!
    fi
    if "$@" >> "$INSTALL_LOG" 2>&1; then
        progress_stop_spinner
        progress_mark "$percent" "$label"
    else
        local status=$?
        progress_stop_spinner
        printf '\n[%s] Failed at: %s (exit %s). Last 40 log lines:\n' "$BRAND" "$label" "$status" >&2
        tail -n 40 "$INSTALL_LOG" >&2
        return "$status"
    fi
}
progress_finish() {
    progress_stop_spinner
    if [[ -t 2 ]]; then printf '\n' >&2; fi
}
trap progress_finish EXIT

progress_mark 10 "Checking dependencies"

if ((INSTALL_DEPS)); then
    "$ROOT/scripts/deyra-install-dependencies"
elif ((!SKIP_DEPS)) && ! "$ROOT/scripts/deyra-check-dependencies"; then
    if [[ -t 0 ]]; then
        read -r -p "Install the missing dependencies now? [y/N] " answer || answer=""
        case "$answer" in
            y|Y|yes|YES) "$ROOT/scripts/deyra-install-dependencies" ;;
            *) echo "Dependency installation skipped. Run $ROOT/scripts/deyra-install-dependencies or install.sh --install-deps later." ;;
        esac
    else
        echo "Dependency installation skipped in non-interactive mode. Run $ROOT/scripts/deyra-install-dependencies or install.sh --install-deps." >&2
    fi
fi

progress_mark 20 "Dependencies checked"
mkdir -p "$BACKUP" "$LOCAL_BIN" "$DATA_HOME/deyra-shell/wallpapers" "$CONFIG_HOME/deyra-shell"
INSTALL_LOG="$BACKUP/install.log"
: > "$INSTALL_LOG"
progress_mark 25 "Preparing installation"

# Install the UI fonts in the user font directory, including during Rice Updater runs.
if ! bash "$ROOT/scripts/deyra-install-ui-fonts"; then
    echo "Warning: UI fonts unavailable; Quickshell will use fallback fonts." >&2
fi

# Install the shipped desktop configs (Dunst, Matugen and Waybar).
# Existing config directories are backed up before DEYRA files are merged in.
mkdir -p "$BACKUP/config"
for config_name in matugen dunst waybar; do
    source_config="$ROOT/config/$config_name"
    target_config="$CONFIG_HOME/$config_name"
    [[ -d "$source_config" ]] || continue
    if [[ -e "$target_config" ]]; then
        cp -a "$target_config" "$BACKUP/config/$config_name"
    fi
    mkdir -p "$target_config"
    cp -a "$source_config/." "$target_config/"
    if [[ "$config_name" == waybar && -f "$BACKUP/config/waybar/config" ]]; then
        python3 - "$BACKUP/config/waybar/config" "$target_config/config" <<'PYBAR'
import json
from pathlib import Path
import sys
old, new = map(Path, sys.argv[1:])
try:
    previous = json.loads(old.read_text())
    current = json.loads(new.read_text())
    if "custom/language" in previous and isinstance(previous.get("modules-right"), list):
        current["modules-right"] = previous["modules-right"]
        for key in previous["modules-right"]:
            if key not in current and key in previous:
                current[key] = previous[key]
        new.write_text(json.dumps(current, indent=2, ensure_ascii=False) + "\n")
except (OSError, ValueError, TypeError):
    pass
PYBAR
    fi
done
progress_mark 45 "Installing desktop configs"

# Install the Quickshell applications into their standard config directory.
# Existing DEYRA app configs are backed up before project files are updated.
QUICKSHELL_CONFIG="$CONFIG_HOME/quickshell"
mkdir -p "$QUICKSHELL_CONFIG" "$BACKUP/config/quickshell"
for source_config in "$ROOT"/quickshell/*; do
    [[ -d "$source_config" ]] || continue
    config_name="$(basename "$source_config")"
    target_config="$QUICKSHELL_CONFIG/$config_name"
    if [[ -e "$target_config" ]]; then
        cp -a "$target_config" "$BACKUP/config/quickshell/$config_name"
    fi
    mkdir -p "$target_config"
    cp -a "$source_config/." "$target_config/"
done

progress_mark 52 "Installing Quickshell apps"

# Theme terminals when installed; never install terminal packages or replace
# personal kitty.conf / Ghostty configuration. Backups are written by helper.
if ! bash "$ROOT/scripts/deyra-setup-terminal-themes" --auto; then
    echo "Warning: optional terminal theming skipped; Deyra desktop setup continues." >&2
fi

# Select Kitty or Ghostty for the Win+Enter launcher. The helper asks which
# one to use if both exist, and keeps a previously selected preference.
if ! bash "$ROOT/scripts/deyra-setup-default-terminal" --auto; then
    echo "Warning: install Kitty or Ghostty to activate Win+Enter." >&2
fi

# Install Fastfetch's four boxed info groups without replacing user data.
if ! bash "$ROOT/scripts/deyra-setup-fastfetch"; then
    echo "Warning: optional Deyra Fastfetch styling skipped." >&2
fi

# Build and install the native Rust wallpaper gallery.
if [[ -e "$LOCAL_BIN/deyra-wallpaper-gallery" ]]; then
    mkdir -p "$BACKUP/local-bin"
    cp -a "$LOCAL_BIN/deyra-wallpaper-gallery" "$BACKUP/local-bin/deyra-wallpaper-gallery"
fi
progress_run 75 "Building Rust wallpaper gallery" bash "$ROOT/scripts/deyra-build-wallpaper-gallery" "$LOCAL_BIN/deyra-wallpaper-gallery"

if [[ -d "$ROOT/wallpapers" ]]; then
    WALLPAPER_DIR="$DATA_HOME/deyra-shell/wallpapers" python3 "$ROOT/scripts/deyra-wallpapers" seed "$ROOT/wallpapers"
fi
progress_mark 79 "Copying wallpapers"

if [[ -e "$LOCAL_BIN/deyra-core" ]]; then
    mkdir -p "$BACKUP/local-bin"
    cp -a "$LOCAL_BIN/deyra-core" "$BACKUP/local-bin/deyra-core"
fi
progress_run 82 "Building Rust core" bash "$ROOT/scripts/deyra-build-core" "$LOCAL_BIN/deyra-core"
if [[ -e "$LOCAL_BIN/deyra-system-status" ]]; then
    mkdir -p "$BACKUP/local-bin"
    cp -a "$LOCAL_BIN/deyra-system-status" "$BACKUP/local-bin/deyra-system-status"
fi
bash "$ROOT/scripts/deyra-build-system-status" "$LOCAL_BIN/deyra-system-status"

# Install only the launchers and helpers used by the current Quickshell setup.
for script_name in \
    deyra-wallpaper deyra-refresh deyra-performance-mode deyra-dashboard deyra-launcher deyra-wifi deyra-switcher \
    deyra-region deyra-lock-screen deyra-avatar deyra-wallpapers deyra-system deyra-shell-updater deyra-system-updater deyra-layout deyra-bar-settings deyra-bar-stats deyra-configure-fastfetch-autostart \
    deyra-check-dependencies deyra-install-dependencies deyra-install-icon-fonts deyra-restore-niri-default deyra-style-importer; do
    source_file="$ROOT/scripts/$script_name"
    if [[ ! -f "$source_file" ]]; then
        echo "Required project script is missing: $source_file" >&2
        exit 1
    fi
    if [[ -e "$LOCAL_BIN/$script_name" ]]; then
        mkdir -p "$BACKUP/local-bin"
        cp -a "$LOCAL_BIN/$script_name" "$BACKUP/local-bin/$script_name"
    fi
    install -m 0755 "$source_file" "$LOCAL_BIN/$script_name"
done

if [[ -e "$LOCAL_BIN/deyra-integrate-niri.py" ]]; then
    mkdir -p "$BACKUP/local-bin"
    cp -a "$LOCAL_BIN/deyra-integrate-niri.py" "$BACKUP/local-bin/deyra-integrate-niri.py"
fi
install -m 0755 "$ROOT/scripts/deyra-integrate-niri.py" "$LOCAL_BIN/deyra-integrate-niri.py"
"$LOCAL_BIN/deyra-bar-settings" init
progress_mark 85 "Installing launchers"

install -m 0755 "$ROOT/scripts/deyra-compositor" "$LOCAL_BIN/deyra-compositor"
if [[ "$COMPOSITOR" == niri ]]; then
NIRI_CONFIG="$CONFIG_HOME/niri/config.kdl"
NIRI_CONFIG_BACKED_UP=0
mkdir -p "$CONFIG_HOME/niri" "$BACKUP/config/niri"

# If an older DEYRA release replaced the whole config, restore the latest
# available user config backup before integrating the current DEYRA bindings.
if [[ -f "$NIRI_CONFIG" ]] && grep -q '^// Deyra Shell configuration\.' "$NIRI_CONFIG"; then
    previous_config=""
    backup_root="$STATE_HOME/deyra-shell/backups"
    if [[ -d "$backup_root" ]]; then
        while IFS= read -r candidate; do
            if ! grep -q '^// Deyra Shell configuration\.' "$candidate"; then
                previous_config="$candidate"
                break
            fi
        done < <(find "$backup_root" -type f -path '*/config/niri/config.kdl' -print | LC_ALL=C sort -r)
    fi
    if [[ -n "$previous_config" ]]; then
        cp -a "$previous_config" "$NIRI_CONFIG"
        echo "Restored the previous Niri config from $previous_config before adding DEYRA bindings."
    else
        echo "Warning: generated DEYRA config found, but no original Niri backup was found." >&2
    fi
fi

if [[ -e "$NIRI_CONFIG" ]]; then
    cp -a "$NIRI_CONFIG" "$BACKUP/config/niri/config.kdl"
    NIRI_CONFIG_BACKED_UP=1
fi

if ! python3 "$LOCAL_BIN/deyra-integrate-niri.py" "$NIRI_CONFIG" "$LOCAL_BIN"; then
    if ((NIRI_CONFIG_BACKED_UP)); then
        cp -a "$BACKUP/config/niri/config.kdl" "$NIRI_CONFIG"
    else
        rm -f -- "$NIRI_CONFIG"
    fi
    echo "Niri config integration failed; restored the previous config when available." >&2
    exit 1
fi

if command -v niri >/dev/null 2>&1 && ! niri validate; then
    if ((NIRI_CONFIG_BACKED_UP)); then
        cp -a "$BACKUP/config/niri/config.kdl" "$NIRI_CONFIG"
    else
        rm -f -- "$NIRI_CONFIG"
    fi
    echo "Niri validation failed; restored the previous config when available." >&2
    exit 1
fi
progress_mark 91 "Validating Niri config"

# Enable native Niri borders and animations using a tiny Rust palette generator.
# This is optional so a visual enhancement cannot break the basic rice install.
if ! bash "$ROOT/scripts/deyra-apply-windowfx"; then
    echo "Warning: DEYRA WindowFX could not be enabled; your working Niri config was preserved." >&2
fi

# Native terminal blur is optional and validated before changing live files.
if ! bash "$ROOT/scripts/deyra-apply-terminal-blur"; then
    echo "Warning: native terminal blur could not be enabled." >&2
fi

# Stationary wallpaper uses Niri's backdrop; keep it optional on older versions.
if ! bash "$ROOT/scripts/deyra-apply-stationary-wallpaper"; then
    echo "Warning: stationary wallpaper could not be enabled; existing config preserved." >&2
fi

elif [[ "$COMPOSITOR" == mango ]]; then
    bash "$ROOT/scripts/deyra-install-mango" --default
    progress_mark 91 "Preparing MangoWM session (experimental)"
else
    bash "$ROOT/scripts/deyra-install-hyprland" "$CONFIG_HOME" "$LOCAL_BIN" "$BACKUP"
    progress_mark 91 "Preparing Hyprland configuration (beta)"
fi
# Seed the first wallpaper only if the user has not selected one before.
STATE_FILE="$STATE_HOME/deyra-shell/current-wallpaper"
if [[ ! -s "$STATE_FILE" ]]; then
    first_wallpaper="$(find "$DATA_HOME/deyra-shell/wallpapers" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) -print -quit)"
    if [[ -n "$first_wallpaper" ]]; then
        mkdir -p "$(dirname "$STATE_FILE")"
        printf '%s\n' "$first_wallpaper" > "$STATE_FILE"
    fi
fi

"$LOCAL_BIN/deyra-configure-fastfetch-autostart"
if ! bash "$ROOT/scripts/deyra-setup-starship"; then
    echo "Warning: Starship prompt setup skipped; Deyra desktop setup continues." >&2
fi
progress_mark 95 "Configuring desktop services"

if [[ -s "$STATE_FILE" && ( "$COMPOSITOR" == niri && -n "${NIRI_SOCKET:-}" || "$COMPOSITOR" == hyprland && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" || "$COMPOSITOR" == mango && -n "${MANGO_INSTANCE_SIGNATURE:-}" ) ]]; then
    if ! progress_run 98 "Applying wallpaper" "$LOCAL_BIN/deyra-wallpaper" --restore; then
        echo "Warning: saved wallpaper could not be applied. Check awww/swaybg." >&2
    fi
    if ! progress_run 99 "Applying desktop colors" "$LOCAL_BIN/deyra-refresh" --startup; then
        echo "Warning: palette could not be applied. Check Matugen." >&2
    fi
fi

mkdir -p "$STATE_HOME/deyra-shell"
printf '%s\n' "$COMPOSITOR" > "$STATE_HOME/deyra-shell/installed-compositor"
# Record the checkout and installed commit only after successful installation.
if command -v git >/dev/null 2>&1 && [[ "$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null || true)" == "$ROOT" ]]; then
    printf '%s\n' "$ROOT" > "$STATE_HOME/deyra-shell/update-source"
    git -C "$ROOT" rev-parse HEAD > "$STATE_HOME/deyra-shell/installed-revision"
fi

progress_mark 100 "Installation complete"
progress_finish
trap - EXIT

echo "$BRAND installed for $COMPOSITOR. Dashboard: $LOCAL_BIN/deyra-dashboard (Super+Shift+Space)."
echo "Backup: $BACKUP"
echo "Installation log: $INSTALL_LOG"
echo "Run $LOCAL_BIN/deyra-check-dependencies to check required commands."
