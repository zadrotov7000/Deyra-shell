#!/usr/bin/env python3
"""Migrate legacy rice leftovers and integrate DEYRA startup, wallpaper, and Wi-Fi binds."""
from __future__ import annotations

from pathlib import Path
import json
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime


def find_block_end(text: str, opening: int) -> int:
    depth = 0
    quoted = False
    escaped = False
    line_comment = False
    block_comment = False
    index = opening
    while index < len(text):
        char = text[index]
        pair = text[index:index + 2]
        if line_comment:
            if char == "\n":
                line_comment = False
        elif block_comment:
            if pair == "*/":
                block_comment = False
                index += 1
        elif quoted:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                quoted = False
        elif pair == "//":
            line_comment = True
            index += 1
        elif pair == "/*":
            block_comment = True
            index += 1
        elif char == '"':
            quoted = True
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index
        index += 1
    raise ValueError("Niri config has an unclosed block")






def remove_keybindings(text: str, keys: list[str]) -> str:
    """Remove existing bindings for keys that DEYRA deliberately takes over."""
    for key in keys:
        pattern = re.compile(r"(?m)^[ \t]*" + re.escape(key) + r"\b[^\n]*\{")
        match = pattern.search(text)
        while match:
            line_end = text.find("\n", match.start())
            if line_end < 0:
                line_end = len(text)
            opening = text.find("{", match.start(), line_end)
            if opening < 0:
                break
            closing = find_block_end(text, opening)
            end = closing + 1
            if end < len(text) and text[end] == "\n":
                end += 1
            text = text[:match.start()] + text[end:]
            match = pattern.search(text)
    return text

def normalize_key(key: str) -> tuple[str, ...]:
    parts = key.split("+")
    modifiers = {"Super" if part == "Mod" else "Control" if part == "Ctrl" else part for part in parts[:-1]}
    return tuple(sorted(modifiers) + [parts[-1]])


def remove_network_applet(text: str) -> str:
    """Remove only standalone legacy nm-applet startup commands."""
    return re.sub(
        r'(?m)^[ \t]*(?:spawn-at-startup[ \t]+"nm-applet"(?:[ \t]+"--indicator")?|spawn-sh-at-startup[ \t]+"nm-applet(?: --indicator)?")[ \t]*;?[ \t]*(?://[^\n]*)?(?:\n|$)',
        "",
        text,
    )


def update_network_applet(config_path: Path) -> int:
    """Back up and validate a focused edit without rebuilding any binds."""
    if config_path.is_symlink() or not config_path.is_file():
        raise ValueError("Expected a regular Niri configuration file; no changes made")
    original = config_path.read_text()
    updated = remove_network_applet(original)
    if updated == original:
        print("No legacy nm-applet startup found; Niri config unchanged.")
        return 0
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", suffix=".kdl",
        prefix=".deyra-wifi-", dir=config_path.parent, delete=False,
    ) as candidate:
        candidate.write(updated)
        candidate_path = Path(candidate.name)
    try:
        if subprocess.run(["niri", "validate", "--config", str(candidate_path)]).returncode:
            raise ValueError("Niri validation failed; original configuration unchanged")
        backup = config_path.with_name(
            config_path.name + ".deyra-wifi-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f") + ".bak"
        )
        shutil.copy2(config_path, backup)
        shutil.copymode(config_path, candidate_path)
        candidate_path.replace(config_path)
        print(f"Removed legacy nm-applet startup. Backup: {backup}")
    finally:
        candidate_path.unlink(missing_ok=True)
    return 0


def main() -> int:
    if len(sys.argv) == 3 and sys.argv[1] == "--wifi-only":
        return update_network_applet(Path(sys.argv[2]))
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} NIRI_CONFIG LOCAL_BIN_DIR", file=sys.stderr)
        return 2

    config_path = Path(sys.argv[1])
    local_bin = Path(sys.argv[2])
    text = config_path.read_text() if config_path.exists() else ""
    # Remove legacy TQQ-managed startup, bindings and effects before installing Deyra.
    # The installer has already backed up the original configuration.
    text = re.sub(r"(?ms)^[ \t]*// BEGIN TQQ (NIRI STARTUP|NIRI BINDS|TERMINAL BIND|TERMINAL STARTUP|LAUNCHER WINDOW RULE|WALLPAPER WINDOW RULE|WALLPAPER LAYER RULE|WINDOWFX|TERMINAL BLUR|STATIONARY WALLPAPER)\n.*?^[ \t]*// END TQQ \1[ \t]*(?:\n|$)", "", text)
    text = remove_network_applet(text)
    text = re.sub(r'(?m)^[ \t]*(?:spawn-at-startup|spawn-sh-at-startup)[ \t]+"waybar"[ \t]*;?[ \t]*(?:\n|$)', "", text)

    # Remove a standalone terminal-only shortcut left by the focused updater,
    # before rebuilding the managed DEYRA bind block on a full install.
    text = re.sub(
        r"(?ms)^[ \t]*// BEGIN DEYRA TERMINAL BIND\n.*?^[ \t]*// END DEYRA TERMINAL BIND[ \t]*(?:\n|$)",
        "",
        text,
    )
    # Remove the focused terminal updater's startup block before rebuilding.
    text = re.sub(
        r"(?ms)^// BEGIN DEYRA TERMINAL STARTUP\n.*?^// END DEYRA TERMINAL STARTUP[ \t]*(?:\n|$)",
        "",
        text,
    )
    # Remove only previously generated DEYRA blocks. Every user setting and bind stays intact.
    text = re.sub(
        r"(?ms)^// BEGIN DEYRA LAUNCHER WINDOW RULE\n.*?^// END DEYRA LAUNCHER WINDOW RULE[ \t]*(?:\n|$)",
        "",
        text,
    )
    text = re.sub(
        r"(?ms)^// BEGIN DEYRA NIRI STARTUP\n.*?^// END DEYRA NIRI STARTUP[ \t]*(?:\n|$)",
        "",
        text,
    )
    text = re.sub(
        r"(?ms)^[ \t]*// BEGIN DEYRA NIRI BINDS\n.*?^[ \t]*// END DEYRA NIRI BINDS[ \t]*(?:\n|$)",
        "",
        text,
    )
    text = re.sub(
        r"(?ms)^// BEGIN DEYRA WALLPAPER WINDOW RULE\n.*?^// END DEYRA WALLPAPER WINDOW RULE[ \t]*(?:\n|$)",
        "",
        text,
    )

    text = re.sub(
        r"(?ms)^// BEGIN DEYRA WALLPAPER LAYER RULE\n.*?^// END DEYRA WALLPAPER LAYER RULE[ \t]*(?:\n|$)",
        "",
        text,
    )

    # Migrate standalone SwayNC autostart entries left by older DEYRA releases.
    # Do not change unrelated startup commands or user settings.
    text = re.sub(
        r'(?m)^[ \t]*(?:spawn-at-startup|spawn-sh-at-startup)[ \t]+"swaync"[ \t]*(?:\n|$)',
        "",
        text,
    )

    # Remove the old simple Win+Space -> Fuzzel shortcut from earlier DEYRA installs.
    # Keep other user-defined Win+Space actions untouched.
    text = re.sub(
        r'(?m)^[ \t]*(?:Super|Mod)\+Space(?:[ \t]+[^\n{}]*)?[ \t]*\{[ \t]*spawn[ \t]+"fuzzel";[ \t]*\}[ \t]*(?:\n|$)',
        "",
        text,
    )

    # Niri's stock Mod+D calls Fuzzel. Replace ONLY that known stock launcher
    # binding with DEYRA; other user-defined Mod+D actions stay intact.
    text = re.sub(
        r'(?m)^[ \t]*(?:Mod|Super)\+D[^\n{}]*\{\s*spawn\s+"fuzzel";\s*\}[ \t]*(?:\n|$)',
        "",
        text,
    )

    # Remove stale dashboard launch binds left behind by older DEYRA releases.
    # The managed DEYRA block below will add exactly one current dashboard binding.
    text = re.sub(
        r'(?m)^[ \t]*(?:Super|Mod)\+[^\n{}]*hotkey-overlay-title="DEYRA Dashboard"[^\n{}]*\{[^\n]*deyra-dashboard[^\n]*\}[ \t]*(?:\n|$)',
        "",
        text,
    )

    # Migrate known leftovers from earlier Itsuki/Miku-based configs.
    # Keep useful visual settings, but remove stale labels and the duplicate Kitty rule.
    text = re.sub(
        r"(?ms)^[ \t]*// ITSUKI_KITTY_BLUR_BEGIN\n.*?^[ \t]*// ITSUKI_KITTY_BLUR_END[ \t]*(?:\n|$)",
        "",
        text,
    )
    marker_names = {
        "BEGIN ITSUKI RICE STARTUP": "",
        "END ITSUKI RICE STARTUP": "",
        "MIKU_WINDOW_ROUNDING_START": "DEYRA WINDOW ROUNDING START",
        "MIKU_WINDOW_ROUNDING_END": "DEYRA WINDOW ROUNDING END",
        "MIKU_GLOBAL_BLUR": "DEYRA GLOBAL BLUR",
        "MIKU_KITTY_BLUR_BEGIN": "DEYRA KITTY BLUR BEGIN",
        "MIKU_KITTY_BLUR_END": "DEYRA KITTY BLUR END",
    }
    text = re.sub(
        r"(?m)^([ \t]*)// (BEGIN ITSUKI RICE STARTUP|END ITSUKI RICE STARTUP|MIKU_WINDOW_ROUNDING_START|MIKU_WINDOW_ROUNDING_END|MIKU_GLOBAL_BLUR|MIKU_KITTY_BLUR_BEGIN|MIKU_KITTY_BLUR_END)[ \t]*$",
        lambda match: (match.group(1) + "// " + marker_names[match.group(2)]) if marker_names[match.group(2)] else "",
        text,
    )
    text = re.sub(
        r"(?m)^([ \t]*)Super\+Shift\+B[ \t]+hotkey-overlay-title=[^\n]*itsuki-reload-rice[^\n]*\n",
        "",
        text,
    )
    # The power menu now lives inside the Quickshell Control Center.
    text = re.sub(
        r'(?m)^[ \t]*(?:Super|Mod)\+E[ \t]+hotkey-overlay-title="(?:Miku|DEYRA) Power Menu"[^\n]*(?:\n|$)',
        "",
        text,
    )
    text = text.replace('hotkey-overlay-title="Miku Quick Settings"', 'hotkey-overlay-title="DEYRA Quick Settings"')

    # Replace the legacy stock swaylock shortcut, not the user's navigation binds.
    text = re.sub(
        r'(?m)^[ \t]*(?:Mod|Super)\+Alt\+L[ \t]+hotkey-overlay-title="Lock the Screen: swaylock"[ \t]*\{[ \t]*spawn[ \t]+"swaylock";[ \t]*\}[ \t]*(?:\n|$)',
        "",
        text,
    )

    # DEYRA owns Alt+Tab for the radial switcher and Win+Enter for the selected
    # Kitty/Ghostty terminal. Remove only those explicit user-requested binds.
    text = remove_keybindings(text, [
        "Alt+Shift+Tab", "Alt+Tab",
        "Mod+Return", "Super+Return", "Mod+Enter", "Super+Enter",
    ])

    binds_match = re.search(r"(?m)^([ \t]*)binds[ \t]*\{", text)
    if binds_match:
        opening = text.find("{", binds_match.start())
        closing = find_block_end(text, opening)
        binds_body = text[opening + 1:closing]
    else:
        binds_body = ""

    # Niri binds begin with a key chord; action flags may follow before the action block.
    used = {
        normalize_key(match.group(1))
        for match in re.finditer(
            r"(?m)^[ \t]*([A-Za-z0-9_+.-]+)[ \t]*(?:[^\n{}]*)\{",
            binds_body,
        )
    }

    def choose(candidates: list[str]) -> str:
        for candidate in candidates:
            if normalize_key(candidate) not in used:
                used.add(normalize_key(candidate))
                return candidate
        raise ValueError("No free keybinding among: " + ", ".join(candidates))

    # Reserve Win+B for wallpaper selection. Never fall back to Win+Space: that is a common input/language-switch shortcut.
    # The launcher uses Win+D, then modified D combinations only.
    wallpaper_key = choose(["Mod+B", "Mod+Shift+B", "Mod+Alt+B", "Mod+Ctrl+B"])
    launcher_key = choose(["Mod+D", "Mod+Shift+D", "Mod+Alt+D", "Mod+Ctrl+D"])

    wallpaper = json.dumps(str(local_bin / "deyra-wallpaper"), ensure_ascii=False)
    wifi_key = choose(["Mod+N", "Mod+Shift+N", "Mod+Ctrl+N"])
    wifi_menu = json.dumps(str(local_bin / "deyra-wifi"), ensure_ascii=False)
    dashboard_key = choose(["Mod+Shift+Space", "Mod+Alt+Space", "Mod+Ctrl+Space"])
    dashboard = json.dumps(str(local_bin / "deyra-dashboard"), ensure_ascii=False)
    lock_key = choose(["Mod+Alt+L", "Mod+L", "Mod+Alt+Shift+L", "Mod+Shift+L", "Mod+Ctrl+L", "Mod+Ctrl+Shift+L"])
    lock_screen = json.dumps(str(local_bin / "deyra-lock-screen"), ensure_ascii=False)

    # Niri does not supply default keybindings once a binds block is customized.
    # Restore native screenshot actions only if the user has not bound those keys.
    screenshot_lines = []
    screenshot_actions = (
        ("Print", "screenshot", "Select Screenshot Area"),
        ("Ctrl+Print", "screenshot-screen", "Screenshot Screen"),
        ("Alt+Print", "screenshot-window", "Screenshot Window"),
    )
    for key, action, title in screenshot_actions:
        normalized = normalize_key(key)
        if normalized not in used:
            used.add(normalized)
            screenshot_lines.append(
                f'    {key} hotkey-overlay-title="{title}" {{ {action}; }}\n'
            )

    # Useful when a laptop needs Fn+Print or has an awkward Print key.
    # Do not override an existing shortcut used by other applications.
    screenshot_key = next(
        (
            candidate
            for candidate in ("Mod+Shift+S", "Mod+Alt+S", "Mod+Ctrl+S")
            if normalize_key(candidate) not in used
        ),
        None,
    )
    if screenshot_key:
        used.add(normalize_key(screenshot_key))
        screenshot_lines.append(
            f'    {screenshot_key} hotkey-overlay-title="DEYRA Screenshot" {{ screenshot; }}\n'
        )

    # Restore common Niri workspace and audio controls only when unbound.
    standard_lines = []
    for index in range(1, 10):
        for key, action in (
            (f"Mod+{index}", f"focus-workspace {index}"),
            (f"Mod+Ctrl+{index}", f"move-column-to-workspace {index}"),
        ):
            normalized = normalize_key(key)
            if normalized not in used:
                used.add(normalized)
                standard_lines.append(f"    {key} {{ {action}; }}\n")

    volume_actions = (
        ("XF86AudioRaiseVolume", 'spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "0.05+" "-l" "1.0"'),
        ("XF86AudioLowerVolume", 'spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "0.05-"'),
        ("XF86AudioMute", 'spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"'),
        ("XF86AudioMicMute", 'spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SOURCE@" "toggle"'),
    )
    for key, action in volume_actions:
        normalized = normalize_key(key)
        if normalized not in used:
            used.add(normalized)
            standard_lines.append(f"    {key} allow-when-locked=true {{ {action}; }}\n")

    managed_binds = (
        "\n    // BEGIN DEYRA NIRI BINDS\n"
        f'    {wallpaper_key} hotkey-overlay-title="DEYRA Wallpaper Picker" {{ spawn {wallpaper}; }}\n'
        f'    {wifi_key} hotkey-overlay-title="DEYRA Wi-Fi" {{ spawn {wifi_menu}; }}\n'
        '    Alt+Tab hotkey-overlay-title="DEYRA Window Switcher" { spawn ' + json.dumps(str(local_bin / "deyra-switcher"), ensure_ascii=False) + ' "next"; }\n'
        '    Alt+Shift+Tab hotkey-overlay-title="DEYRA Window Switcher" { spawn ' + json.dumps(str(local_bin / "deyra-switcher"), ensure_ascii=False) + ' "previous"; }\n'
        f'    {dashboard_key} hotkey-overlay-title="DEYRA Dashboard" {{ spawn {dashboard}; }}\n'
        f'    {launcher_key} hotkey-overlay-title="DEYRA App Launcher" {{ spawn {json.dumps(str(local_bin / "deyra-launcher"), ensure_ascii=False)}; }}\n'
        f'    Mod+Return hotkey-overlay-title="DEYRA Terminal" {{ spawn {json.dumps(str(local_bin / "deyra-terminal"), ensure_ascii=False)}; }}\n'
        f'    {lock_key} hotkey-overlay-title="Lock Screen" {{ spawn {lock_screen}; }}\n'
        + "".join(screenshot_lines)
        + "".join(standard_lines)
        + "    // END DEYRA NIRI BINDS\n"
    )
    if binds_match:
        text = text[:closing] + managed_binds + text[closing:]
    else:
        text = text.rstrip() + "\n\nbinds {" + managed_binds + "}\n"

    startup_entries = [
        f'spawn-at-startup {json.dumps(str(local_bin / "deyra-terminal"), ensure_ascii=False)} "--deyra-prewarm"'
    ]
    startup_apps = ["dunst"]
    if shutil.which("blueman-applet"):
        startup_apps.append("blueman-applet")
    bar_start = 'spawn-at-startup "quickshell" "--no-duplicate" "--config" "deyra-bar"'
    if bar_start not in [line.strip() for line in text.splitlines()]:
        startup_entries.append(bar_start)
    for app in startup_apps:
        if not re.search(
            r"(?m)^\s*(?:spawn-at-startup|spawn-sh-at-startup)\b[^\n]*\b" + app + r"\b",
            text,
        ):
            startup_entries.append(f"spawn-at-startup {json.dumps(app)}")
    # The language OSD listens to Niri IPC without polling or grabbing focus.
    language_start = 'spawn-at-startup "quickshell" "--no-duplicate" "--config" "deyra-language"'
    if language_start not in text.splitlines():
        startup_entries.append(language_start)
    restore_cmd = json.dumps(str(local_bin / "deyra-wallpaper"), ensure_ascii=False)
    if not re.search(r"(?m)^\s*spawn-at-startup\s+\"[^\"]*deyra-wallpaper\"[^\n]*--restore", text):
        startup_entries.append(f"spawn-at-startup {restore_cmd} \"--restore\"")
    if startup_entries:
        startup_block = (
            "// BEGIN DEYRA NIRI STARTUP\n"
            + "\n".join(startup_entries)
            + "\n// END DEYRA NIRI STARTUP\n\n"
        )
        binds_match = re.search(r"(?m)^([ \t]*)binds[ \t]*\{", text)
        insertion = binds_match.start() if binds_match else len(text)
        text = text[:insertion] + startup_block + text[insertion:]


    layer_rule = (
        "\n// BEGIN DEYRA WALLPAPER LAYER RULE\n"
        "layer-rule {\n"
        '    match namespace="^deyra-wallpaper-gallery$"\n'
        "    shadow {\n"
        "        off\n"
        "    }\n"
        "}\n"
        "// END DEYRA WALLPAPER LAYER RULE\n"
    )
    text = text.rstrip() + "\n" + layer_rule

    config_path.parent.mkdir(parents=True, exist_ok=True)
    config_path.write_text(text)
    print(
        "Preserved user Niri settings; migrated legacy rice labels, removed the duplicate Kitty rule, "
        f"and added DEYRA wallpaper ({wallpaper_key}), Quickshell Wi-Fi ({wifi_key}), radial Alt+Tab, dashboard ({dashboard_key}), lock ({lock_key}), launcher ({launcher_key}), terminal (Mod+Return), screenshots ({screenshot_key or 'Print'}), native workspace/audio controls, and Dunst/Quickshell bar/Bluetooth applet startup when available."
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError) as error:
        print(f"Niri integration failed: {error}", file=sys.stderr)
        raise SystemExit(1)
