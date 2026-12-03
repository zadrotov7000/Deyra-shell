# Deyra Shell

A lightweight, customizable Wayland desktop shell designed for everyday use, including low-end laptops. Built with Quickshell (QML), Rust and C, Deyra Shell combines animated desktop panels, wallpaper-driven colors and integrated system controls.

**Niri · Hyprland (experimental) · Quickshell · QML · Rust · C · GTK4 · Matugen**

## Features

- Native Quickshell bar with configurable modules, workspaces, clock and system tray.
- Control Center with calendar, weather, media, system information, network and power controls.
- Animated application launcher with search and application icons.
- Radial wallpaper gallery written in Rust using GTK4.
- Dynamic colors powered by Matugen, with matching terminal and notification themes.
- Compact volume and brightness sliders.
- Radial Alt+Tab window switcher.
- Session lock screen with PAM authentication, wallpaper blur and profile avatar.
- NetworkManager-powered Wi-Fi panel and Bluetooth controls.
- Kitty and Ghostty themes, Fastfetch styling and a Starship prompt.
- Lightweight native helpers for system monitoring and desktop integration.
- Built-in shell updater and graphical system updater on supported distributions.

## Compositor support

| Compositor | Status |
| --- | --- |
| Niri | Primary supported compositor |
| Hyprland | Experimental integration |

Hyprland support includes separate configuration files, a compositor IPC adapter and shell shortcuts. Runtime compatibility is not fully tested. Niri-specific window effects and native terminal blur are not available on Hyprland.

## Installation

Deyra Shell is developed primarily on Debian 13 (Trixie). Dependency installation recipes are also available for several other distributions, but compatibility may vary.

Install Niri or Hyprland first and start it once to generate its default configuration. Run the installer as your normal desktop user, not as root.

```bash
git clone https://github.com/zadrotov7000/Deyra-shell.git
cd Deyra-shell
bash install.sh
```

The terminal installer displays a battery-style progress indicator and lets you choose Niri or experimental Hyprland integration. It checks dependencies, offers to install missing ones and backs up affected configuration files.

### Installer options

```bash
bash install.sh --niri
bash install.sh --hyprland
bash install.sh --install-deps
bash install.sh --skip-deps
```

For Hyprland, the installer creates separate configuration includes instead of replacing your main configuration. Review existing shortcuts, follow the printed instructions to enable the generated include and restart Hyprland.

Core dependencies include Quickshell with PAM and QtQuick.Effects support, Matugen, Rust/Cargo, a C compiler, GTK4, GTK4 Layer Shell, Dunst, NetworkManager, PipeWire/WirePlumber, brightnessctl and playerctl.

## Keybindings

| Shortcut | Action |
| --- | --- |
| Super + Enter | Open Kitty or Ghostty |
| Super + D | Application launcher |
| Super + B | Wallpaper gallery |
| Super + N | Wi-Fi panel |
| Super + Shift + Space | Control Center |
| Super + Alt + L | Lock screen |
| Alt + Tab | Window switcher |

Existing compositor configuration may affect shortcut availability. Niri integration also supports workspace and screenshot shortcuts; Hyprland retains your existing workspace and screenshot bindings.

## Wallpapers and themes

Add your wallpapers through the gallery or place images in the repository's `wallpapers/` directory before installation. Existing user wallpapers are preserved. Matugen generates matching colors for the shell, terminals and notifications when a wallpaper changes.

## Updating

Open Control Center → System → Shell Updater to check for and install Deyra Shell updates.

Alternatively, update manually:

```bash
cd ~/Deyra-shell
git pull --ff-only
bash install.sh
```

The updater uses the official Git checkout on the main branch and refuses to overwrite uncommitted changes or diverged history. Configuration backups and installation logs are retained. For compatibility with existing installations, some internal executable names and configuration paths retain their original names.

The separate System Updater uses PackageKit and graphical Polkit authentication on supported distributions. It does not update Flatpak or Pacstall packages and does not automatically reboot the system.

## Project structure

| Directory | Purpose |
| --- | --- |
| `quickshell/` | Desktop UI, panels, launcher, lock screen and switcher |
| `tqq-core/` | Rust runtime and desktop helpers |
| `native/` | C system-status helper |
| `wallpaper-gallery/` | Rust/GTK4 wallpaper selector |
| `windowfx/` | Optional Niri window effects |
| `config/` | Themes, color templates and desktop configuration |
| `scripts/` | Installer, updates and compositor integration |
| `wallpapers/` | Wallpaper collection |
| `docs/` | Additional setup and migration documentation |

## Contributing

Issues, suggestions and pull requests are welcome. Bug reports should include your distribution, compositor version and relevant logs.

## Credits and license

Deyra Shell builds on the original [TQQ Niri Rice](https://github.com/zadrotov7000/TQQ-Niri-rice) project.

Thanks to the Niri, Hyprland, Quickshell, Matugen, GTK and wider Linux desktop communities.

See [LICENSE](LICENSE) for license information.
