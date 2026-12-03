# Deyra Shell

The terminal installer offers Niri and experimental Hyprland integration. Install your compositor and start it once before running `./install.sh`. Use `--niri` or `--hyprland` to select explicitly. Hyprland generates separate `deyra-shell.lua` and `deyra-shell.conf` includes; review conflicting binds, then enable the appropriate include as printed by the installer and restart Hyprland. Niri-specific window effects and native blur are not ported. Hyprland runtime compatibility is not yet verified.

A lightweight, customizable Wayland desktop shell for Niri, inspired by *The Quintessential Quintuplets*. Built around Quickshell and Rust, with animated panels, wallpaper-driven colors and a compact interface designed with low-end laptops in mind.

**Niri · Quickshell / QML · C · Rust · GTK4 · Matugen · Dunst**

## Screenshots

### Desktop

![TQQ desktop with the Itsuki wallpaper and native Quickshell bar](screenshots/desktop.webp)

### Native bar & Matugen

![Quickshell bar with a wallpaper-derived Matugen palette](screenshots/bar-matugen.webp)

The island-style bar automatically adapts its colors to the active wallpaper through Matugen. Choose which system modules to display in the Control Center.

<table>
  <tr>
    <td align="center" width="50%"><b>Brightness slider</b></td>
    <td align="center" width="50%"><b>Volume slider</b></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/brightness.webp" alt="Brightness popup"></td>
    <td align="center"><img src="screenshots/volume.webp" alt="Volume popup"></td>
  </tr>
</table>

### Wallpaper gallery

![Radial wallpaper gallery](screenshots/wallpaper-gallery.webp)

A compact, animated Rust/GTK4 wallpaper selector. Changing the wallpaper also refreshes the Matugen palette.

### Terminal blur & Fastfetch

<table>
  <tr>
    <td align="center" width="50%"><b>Itsuki palette</b></td>
    <td align="center" width="50%"><b>Miku palette</b></td>
  </tr>
  <tr>
    <td><img src="screenshots/terminal-itsuki.webp" alt="Kitty and Fastfetch with warm Matugen colors" width="100%"></td>
    <td><img src="screenshots/terminal-miku.webp" alt="Kitty and Fastfetch with cool Matugen colors" width="100%"></td>
  </tr>
</table>

The terminal background, window borders and boxed Fastfetch layout share wallpaper-derived colors. Native Niri Xray blur softens the wallpaper behind the terminal while keeping text sharp. Both screenshots show Kitty; matching Ghostty themes are also available.

### Control Center

![Quickshell Control Center](screenshots/control-center.webp)

Calendar, clock, weather, media playback, system information, brightness, volume and power controls in one panel.

### Application launcher & bar customization

<table>
  <tr>
    <td align="center" width="66%"><b>Application launcher</b></td>
    <td align="center" width="34%"><b>Bar module settings</b></td>
  </tr>
  <tr>
    <td valign="top"><img src="screenshots/launcher.webp" alt="Application search and icons" width="100%"></td>
    <td valign="top"><img src="screenshots/bar-settings.webp" alt="Selectable bar modules" width="100%"></td>
  </tr>
</table>

Search installed applications using the launcher, and customize the bar's right-side modules without editing QML manually.

## Features

- **TQQ typography** — Manrope for UI text, Space Grotesk for headings and JetBrains Mono for clocks and numerical indicators. The installer fetches missing open-source fonts into the user font directory (no sudo); system fallback is used if downloads are unavailable.
- **Native Quickshell bar** — island layout, workspaces, clock, launcher, system tray, optional CPU/RAM gauges and animated Matugen borders.
- **Volume & brightness** — compact animated sliders under the bar icons, without hover tooltips.
- **Control Center** — calendar, weather, media, system information, network and power controls, avatar and bar settings.
- **Application launcher** — animated search panel with real application icons.
- **Radial wallpaper gallery** — compact Rust/GTK4 gallery that rolls up from the bottom of the screen, with a larger selected preview and aspect-ratio-aware images.
- **Dynamic colors** — Matugen updates the bar, panels, terminal themes, Fastfetch and optional window borders when a wallpaper changes; awww/swww provides animated wallpaper transitions when available.
- **Radial Alt+Tab** — browse application icons in a ring and release Alt to switch windows.
- **Lock screen** — Quickshell session lock with PAM authentication, blurred wallpaper, profile avatar, weather and calendar.
- **Wi-Fi panel** — NetworkManager-powered network selection.
- **Terminal themes** — matching Kitty and Ghostty themes with optional native Niri Xray background blur. Kitty defaults to independent processes for rendering stability, with optional prewarmed fast startup.
- **Rust runtime core** — telemetry, keyboard layout events, bar settings and avatar helpers.
- **Fastfetch & Dunst** — compact system information and lightweight notifications.
- **Starship prompt** — a minimal two-line username/hostname and clock with Matugen-aware ANSI colors.

The previous Waybar configuration remains available as a fallback. TQQ aims to keep resource usage low, but performance depends on your hardware and configuration.

## Installation

Deyra Shell is based on TQQ Niri Rice. The original source repository is retained at [TQQ Niri Rice](https://github.com/zadrotov7000/TQQ-Niri-rice). Wallpaper images are not bundled; add your own images via the wallpaper gallery or place them in `wallpapers/` before installation. Existing user wallpapers and internal TQQ configuration paths are preserved.

The project is developed primarily on Debian 13 (Trixie). Other distributions have dependency-installation recipes, but compatibility may vary.

```bash
git clone https://github.com/zadrotov7000/Deyra-shell.git
cd Deyra-shell
./install.sh
```

The installer checks dependencies and offers to install missing ones. It backs up affected configurations before making changes and does not uninstall system packages.

Use `./install.sh --install-deps` to explicitly install dependencies or `./install.sh --skip-deps` to skip dependency installation.

Core dependencies include Niri, Quickshell (with PAM and QtQuick.Effects), Matugen, Starship, Rust/Cargo, GTK4 and GTK4 Layer Shell, Dunst, NetworkManager, PipeWire/WirePlumber, brightnessctl and playerctl. See the [detailed setup guide](docs/legacy-setup.md#dependencies) for additional requirements.

## Keybindings

| Shortcut | Action |
| --- | --- |
| Super + Enter | Open Kitty or Ghostty |
| Super + B | Toggle wallpaper gallery |
| Super + D | Application launcher |
| Super + N | Wi-Fi panel |
| Super + Shift + Space | Control Center |
| Super + Alt + L | Lock screen |
| Alt + Tab | Radial window switcher |
| Super + 1–9 | Switch workspaces |
| Print | Screenshot selection |

These are the preferred shortcuts. The installer may choose alternatives for occupied bindings and preserves unrelated Niri settings.

## Updating

Open Control Center → System → Rice Updater (below Power & Battery). Check for updates, then confirm **Update rice**. The updater uses your registered official Git checkout on `main`, refuses local Git changes or diverged history, and runs the installer with `--skip-deps`. Existing shipped configs are backed up (custom edits to those files may need to be restored manually). The update runs independently of the panel; reopen it to see the result. There is no background polling when the panel is closed. Installation output is saved in `~/.local/state/tqq-niri-rice/update.log` (or `$XDG_STATE_HOME`). If an update fails after pulling, check again to retry installation. For existing installations, use `git pull --ff-only` followed by `bash scripts/update-lockscreen` to add the updater, or run the full installer.

The Control Center system-status query now uses a small compiled C helper (no additional library dependencies beyond libc; existing system commands are still used). The installer builds it with `cc`, tests its JSON contract, and installs a Python fallback if the compiler or `timeout` is unavailable. Wi-Fi scanning, radio changes and package transactions retain their existing Python implementations.

System Updater in Control Center → System sits next to Rice Updater. It uses PackageKit and graphical Polkit authentication, with a review dialog, progress, details and persistent logs. No terminal opens. Closing Control Center does not cancel the detached helper. Check updates before installing. Debian/Ubuntu and Fedora dependencies are included in install-dependencies; other non-rolling distributions need a compatible PackageKit backend, Python D-Bus/GObject bindings and a graphical Polkit agent. Existing Debian users updating with Rice Updater need to install packagekit, packagekit-tools, python3-dbus, python3-gi and mate-polkit once. Arch-family, Tumbleweed/Slowroll and image-based systems are explicitly unsupported by this GUI until a full native upgrade implementation is available. Flatpak and Pacstall are not included. No automatic reboot.

Manual component updates:

```bash
cd ~/Deyra-shell
git pull --ff-only
```

Run only the updater for the component you want to refresh:

| Component | Command |
| --- | --- |
| Quickshell bar and Rust core | `bash scripts/update-bar` |
| Wallpaper gallery | `bash scripts/update-wallpaper-gallery` |
| Lock screen and Control Center | `./scripts/update-lockscreen` |
| Kitty/Ghostty themes | `./scripts/setup-terminal-themes --all` |
| Starship prompt | `bash scripts/setup-starship` |
| Terminal selection and fast startup | `bash scripts/apply-terminal-bind --auto` |
| Native terminal blur | `bash scripts/apply-terminal-blur` |
| Optional window effects | `./scripts/apply-windowfx` |

Native terminal blur requires a compatible Niri build and blurs the wallpaper rather than other application windows.

The Starship setup installs the TQQ prompt in `~/.config/starship.toml` (or `$XDG_CONFIG_HOME`), backs up existing files before changing them, and initializes Starship once in the default Bash or Zsh startup file. It respects symlink-managed files and a custom `STARSHIP_CONFIG`. ANSI colors follow the active terminal palette. Starship is installed by the dependency installer when available in enabled repositories; no external repositories are enabled automatically.

### Fast Kitty startup

Kitty now defaults to a fresh process for each Win+Enter launch. This avoids reusing a potentially corrupted long-lived renderer. No existing terminal process is killed, and Ghostty is unaffected. The Niri startup hook is a no-op by default.

Optional: enable shared-instance prewarming with `mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/tqq-niri-rice" && touch "${XDG_CONFIG_HOME:-$HOME/.config}/tqq-niri-rice/kitty-fast-start"`, then log out and back in. Remove that marker to return to independent processes. Hidden startup requires a Kitty version supporting `--start-as=hidden`. If glyph corruption recurs, disable the optional mode.

The launcher prefers the official per-user Kitty binary at `~/.local/kitty.app/bin/kitty` if installed. Debian's older Kitty may not support hidden mode; see the [official Kitty installation instructions](https://sw.kovidgoyal.net/kitty/binary/) if you want to upgrade. TQQ does not automatically download or replace terminal packages.

Existing users can apply the launcher change without rebuilding the rice using `bash scripts/setup-default-terminal --auto`. New terminal launches use the new behavior immediately. Close old terminal windows normally when convenient; log out and back in to release any previous hidden process.

For detailed migration commands, dependency troubleshooting and older configurations, see the [setup and migration reference](docs/legacy-setup.md).

## Project structure

| Directory | Purpose |
| --- | --- |
| `quickshell/` | Bar, panels, launcher, lock screen and switcher |
| `wallpaper-gallery/` | Native Rust/GTK4 wallpaper gallery |
| `config/` | Themes, Matugen templates, notifications and fallback Waybar |
| `scripts/` | Installation, updates and integration helpers |
| `wallpapers/` | Optional user-supplied wallpaper collection (empty by default) |
| `docs/` | Setup and migration documentation |
| `screenshots/` | Desktop and feature previews |

## Contributing

Issues, suggestions and pull requests are welcome. If you report a bug, include your distribution, Niri version and relevant logs.

## Acknowledgements

Thanks to the Niri, Quickshell, Matugen, GTK, Dunst and wider Linux desktop communities. The project is inspired by *The Quintessential Quintuplets*; it is an unofficial fan project.
