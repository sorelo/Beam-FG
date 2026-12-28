# Beam-FG

Native Frame Generation integration for **BeamNG.drive** (`0.41+`), adding in-game **Options → Graphics** controls with zero-copy DX12 DLSS-G HUD isolation, SDR/HDR support, automatic updates, and clean uninstallation.

## Highlights

- **Built-in precision Frame Pacer** — Optional **base (ungenerated) FPS** cap in **Options → Graphics** (`20–240` base FPS) using monotonic QPC timing, an adaptive high-resolution waitable timer, and a sub-millisecond spin-wait for flat, stutter-free frame pacing with live slider updates. Frame Generation multiplies displayed FPS on top.
- **Native BeamNG graphics menu** — Adds Frame Generation toggle and multiplier controls directly inside **Options → Graphics**, matching BeamNG's UI language and remembering your selection between launches.
- **Zero-copy DLSS-G HUD detection** — Tags BeamNG's post-tonemap HUDless compute buffer right before UI compositing so speedometers, gauges, and UI stay sharp in motion with zero copy overhead or FPS loss.
- **DX12 VRAM leak protection** — Releases Streamline/OptiScaler swapchain resources on resizes and context switches, preventing VRAM buildup during resolution or display changes.
- **Clean uninstall & legacy cleanup** — Removes every injected binary, config, shader override, UI patch, and hidden setting from both current and earlier `FrameGenNG` installs so no orphan entries stay in BeamNG's menu.
- **Automatic HDR10 bridge** — Automatically routes BeamNG's DX12 HDR output to DLSS-G without altering your Steam installation's shader files.
- **Restore points & diagnostics** — Verifies SHA-256 package hashes before touching game files, creates automatic restore points before every change, and exports sanitized diagnostic ZIPs when needed.

## Supported Hardware & Multipliers

| Selected BeamNG Upscaler | Frame Generation Engine | Multipliers | Hardware Support |
| --- | --- | --- | --- |
| **DLSS** | NVIDIA DLSS-G | `2×`, `3×`, `4×` | GeForce RTX 20, 30, 40, and 50 series (and matching RTX Workstation GPUs) |
| **XeSS** | Intel XeSS-FG | `2×` | GPUs and drivers with Intel XeSS-FG support |

**Beam-FG** automatically selects the right profile for your GPU:
- **`NativeRTX`** (RTX 40 / 50): Uses native NVIDIA Streamline DLSS-G alongside Ada/Blackwell multi-frame support.
- **`LegacyRTX`** (RTX 20 / 30): Installs the local `d3d12.dll` compatibility path so DLSS-G runs on Turing and Ampere GPUs.
- **`Universal`** (AMD / Intel / other GPUs): Installs the core renderer for XeSS-FG / FidelityFX paths without NVIDIA shims.

> [!NOTE]
> Start with **2×** (especially on RTX 40 or lower base framerates) for the cleanest frame pacing. Because BeamNG computes physics and steering-wheel force feedback on *rendered* frames rather than *generated* frames, aim for at least **30 base FPS** on gamepad/keyboard and **60 base FPS** when driving with a force-feedback wheel.

## Requirements

- **OS:** Windows 10 (version 2004 / build 19041 or newer) or Windows 11 (64-bit)
- **Game:** BeamNG.drive `0.41` running in **DirectX 12**
- **Drivers & Windows Settings:** Up-to-date GPU driver and **Hardware-accelerated GPU scheduling (HAGS)** enabled in Windows for DLSS-G

> [!WARNING]
> **Turn OFF NVIDIA Smooth Motion** in the NVIDIA App (both **Global Settings** and the **BeamNG.drive** profile). Driver-level Smooth Motion conflicts with DX12 swapchain frame generation and causes severe VRAM leaks and screen artifacting.

## Installation

1. Close BeamNG.drive completely.
2. Download the latest `Beam-FG-v*.zip` from [Releases](https://github.com/sorelo/Beam-FG/releases/latest) and extract the `Beam-FG` folder directly into your BeamNG.drive root folder (`Library → Right-click BeamNG.drive → Manage → Browse local files`, so you end up with `<BeamNG.drive>\Beam-FG\Beam-FG Manager.vbs`).
3. Double-click **`Beam-FG Manager.vbs`** and click **Install** (or run `Install Beam-FG.cmd` for CLI mode).
   - If you previously installed `FrameGenNG`, click **Uninstall** first so the manager removes the legacy files and UI overrides cleanly, then click **Install**.
4. Launch BeamNG.drive in **DirectX 12**.
   - BeamNG will show a startup integrity warning mentioning `dxgi.dll` (and `d3d12.dll` on RTX 20/30). This is expected because Beam-FG loads through those proxy libraries—click **Cancel** if you do not want the warning repeated.
5. Open **Options → Graphics**, pick **DLSS** or **XeSS** (restart BeamNG if you switched upscaler), and enable **Frame Generation**.

### Tips & Compatibility Notes

- **Checking generated FPS:** BeamNG's built-in FPS counter measures *base* FPS. On NVIDIA GPUs, press **Alt+R** to view the total displayed frame rate and GPU usage in the NVIDIA App overlay. Capping base FPS so GPU usage stays around 80–90% gives the smoothest pacing.
- **Steam Input & Other Injectors:** Steam Overlay (including the Performance Monitor) and Steam Input remain enabled, while `Hotfix.DisableOverlays=true` continues blocking third-party overlays (Discord, Overwolf, EOS, Galaxy, and Ubisoft) for stability. Remove any other `dxgi.dll` or `d3d12.dll` injector (such as standalone ReShade/SpecialK proxies) from `Bin64` before installing Beam-FG.

## Updating, Game Updates & Clean Uninstall

- **Updating Beam-FG:** `Beam-FG Manager.vbs` checks GitHub Releases automatically on launch. Click **Update to v…** to download, SHA-256 verify, swap the package, and keep your current Frame Generation settings.
- **After a BeamNG update:** Close the game, open **`Beam-FG Manager.vbs`**, and choose **Uninstall → Reinstall after BeamNG update** (or run `Reinstall Beam-FG after BeamNG update.cmd`) to rebuild the UI and HDR shader overrides from the updated game files while preserving your settings.
- **Removing Beam-FG:** Close the game, open **`Beam-FG Manager.vbs`**, and choose **Uninstall → Uninstall** (or run `Uninstall Beam-FG.cmd`). This restores any backed-up files, strips the menu options from BeamNG's UI and settings JSONs, clears the shader cache, and cleans up any leftover `FrameGenNG` state. Afterward you may delete the `<BeamNG.drive>\Beam-FG` folder if you wish.
- **Restore Points & Diagnostics:** Use **Restore points…** in the manager to roll back to an earlier snapshot created before an install/update, or **Diagnostics… → Export diagnostic bundle** to generate a troubleshooting ZIP under `Beam-FG\diagnostics\exports` in your BeamNG user folder.

## Further Documentation

- [Architecture](docs/ARCHITECTURE.md) — how DX12/Vulkan hooking, HUDless tagging, transactional installs, and restore points work
- [Compatibility](docs/COMPATIBILITY.md) — GPU profile selection, HDR10 bridge rules, and multi-frame limits
- [Troubleshooting](docs/TROUBLESHOOTING.md) — fixes for startup warnings, VRAM leaks, washed-out HDR colors, and recovery steps
- [Native Renderer Source](source/renderer/README.md) — upstream OptiScaler base commit, patch stack, and local rebuild instructions (`Build Beam-FG Test Package.cmd`)

## License & Attribution

Beam-FG source code and scripts are licensed under the [GNU General Public License v3.0 or later](LICENSE).

Beam-FG (`https://github.com/sorelo/Beam-FG`) is an upgraded fork of [FrameGenNG](https://github.com/ragnarok179/FrameGenNG) (Copyright © 2026 `ragnarok179`), preserving all required upstream attributions in [NOTICE](NOTICE). It bundles a patched GPLv3 build of [OptiScaler](https://github.com/optiscaler/OptiScaler) alongside RTX 20/30 compatibility components from [dlssg_for_sm86](https://github.com/sdli1995/dlssg_for_sm86) (`sdli1995` / `Coldwood1026`), [MFG-Unlocker](https://github.com/dashdogy/MFG-Unlocker), NVIDIA Streamline/NGX, AMD FidelityFX, and Intel XeSS. See [NOTICE](NOTICE) and [Third-party notices](THIRD_PARTY_NOTICES.md) for complete license details.
