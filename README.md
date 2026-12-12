<p align="center">
  <img src="RttR/RttR.icon/Assets/Image.png" width="140" alt="RttR for iOS/iPadOS App Icon">
</p>

<h1 align="center">Return To The Roots for iOS &amp; iPadOS</h1>

<p align="center">
  Native SwiftUI wrapper and iOS/iPadOS build scripts for
  <a href="https://github.com/Return-To-The-Roots/s25client">Return To The Roots (s25client)</a> —
  the open-source add-on/remake of <em>The Settlers II</em>.
</p>

---

## Features

- **Native Touch UI:** Designed for iPad and iPhone with pinch-to-zoom, kinetic scrolling, touch-friendly menus, and adaptive layouts for portrait, landscape, and Stage Manager windows.
- **Full Input Support:** Finger touch, Apple Pencil, trackpad/mouse, and external hardware keyboards.
- **120 Hz ProMotion &amp; Metal Presentation:** OpenGL ES (via `gl4es`) presented through `CAMetalLayer` with dynamic framerate scaling.
- **Built-in Game Data Importer:** Import your own *The Settlers II Gold* files directly from a folder, ZIP archive, or GOG installer (`.exe`).
- **Multiplayer &amp; Convenience:** LAN and online lobby support, iOS Keychain &amp; AutoFill for lobby login, background autosave, and localization in all 28 game languages.

## Requirements

- **Original Game Files:** This repository does **not** include any copyrighted assets from *The Settlers II*. You must provide your own legal copy of *The Settlers II Gold Edition* (e.g. from GOG).
- **Build Environment:** macOS (Apple Silicon), Xcode with iOS/iPadOS SDK, CMake, Ninja, and Homebrew tools.

## Building from Source

1. Clone this repository and clone `s25client` (with the iOS/Touch UI branch or once merged upstream) into `s25client/`:
   ```bash
   git clone --recursive https://github.com/Return-To-The-Roots/s25client.git s25client
   ```
2. Build the iOS dependencies (`SDL2`, `SDL2_mixer`, `gl4es`, `Boost`, `Lua`, `miniupnpc`, `libsamplerate`, `xz`, `innoextract`) as XCFrameworks:
   ```bash
   ./ios/build-deps.sh
   ```
3. Open `RttR.xcodeproj` in Xcode, select the `RttR` scheme and your simulator or device, and press **Run**.

## License

This project is licensed under the **GNU General Public License v3.0 or later (GPL-3.0-or-later)** — see [LICENSE](LICENSE) for details.
