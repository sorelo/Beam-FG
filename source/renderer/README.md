# Modified OptiScaler source

The `payload/Bin64/dxgi.dll` binary is built from the following upstream OptiScaler commit:

```text
b19cfd29134ab9bc75d654b90f55fb05faca91b2
https://github.com/optiscaler/OptiScaler
```

The renderer changes are split into focused patches applied after the upstream project has been locally rebranded as `BeamFGEngine`:

- `beam-fg-renderer.patch` contains the BeamNG and DirectX integration;
- `xess-responsive-mask.patch` contains the XeSS input-mask compatibility change;
- `vulkan-frame-generation.patch` contains the experimental Vulkan FidelityFX Frame Generation path;
- `vulkan-output-guard.patch` prevents unsupported DLSS-G and XeSS-FG initialization under Vulkan;
- `vulkan-unsupported-passthrough.patch` clears the unsupported Frame Generation backend and leaves Vulkan presentation untouched when the selected upscaler has no supported Vulkan Frame Generation path.
- `vulkan-shutdown-boundary.patch` releases FidelityFX and Vulkan upscaler contexts at the first safe shutdown boundary, even when BeamNG stops presenting before destroying its swapchain.
- `native-upscaler-inputs.patch` feeds native DX12 FSR 3, FidelityFX API, and XeSS upscaler inputs into the Frame Generation pipeline.
- `native-ffx-passthrough.patch` passes BeamNG's native DX12 FidelityFX API calls through safely while preserving Frame Generation input hooks.
- `native-ffx-provider-query.patch` handles FidelityFX DX12 provider queries accurately during initialization and upscaler selection.
- `native-upscaler-timing-guard.patch` guards native upscaler frame timing calculations against invalid or non-monotonic deltas.
- `native-fsr-scrgb-and-frame-size.patch` fixes scRGB HDR format handling and frame-size propagation for the DX12 FidelityFX Frame Generation path.
- `beamng-041.patch` adapts DX12/Vulkan upscaler and Frame Generation hooks for BeamNG.drive `0.41` and adds optional diagnostic FSR capture and disocclusion helpers.
- `dlssg-hud-detection.patch` enables HUDless buffer detection for DLSS-G, aligns HUD tracking reset/cleanup with swapchain resizes and BeamNG exit, and avoids false-positive pre-tonemap upscaler captures.
- `vram-leak-fixes.patch` fixes swapchain release refcount leaks, frees Streamline DLSS-G resources across context/swapchain teardown and resizes, drives `DeferredRelease::Process()` during FG presents, refreshes swapchain metadata/buffers on resize, and drops unused COM refcounts and mip allocations.
- `beamng-dx12-renderpass-hudfix.patch` adds zero-copy DLSS-G `ResourceBarrier` (`UAV -> SRV`) HUDless tagging right after compute tonemapping, bypasses unused descriptor-heap/draw/dispatch tracking on DLSS-G, and guards `Hudfix_Dx12` against `_checkMutex` re-entrancy.
- `beamng-dx12-perf-and-fixes.patch` caches `settings.json` / runtime-state timestamps during polling, expands/normalizes `userFolder` resolution, clears `oldSwapChain` only when `Release` reaches refcount 0, skips unused `ID3D12Device` view detours under DLSS-G, hoists the command-list type check in `hkResourceBarrier`, and synchronizes its diagnostic log state.
- `steam-overlay-enable.patch` keeps Steam Overlay UI drawing enabled in BeamNG (by skipping `SteamNoOverlayUIDrawing=1` in `dllmain.cpp`) while `DisableOverlays=true` continues blocking other third-party overlays.
- `beamng-frame-pacer.patch` replaces the wall-clock limiter in `FrameLimit` with a monotonic QPC phase-locked Frame Pacer (adaptive high-resolution waitable timer + `_mm_pause()` spin-wait and hitch guard) that paces **base (ungenerated) frames** directly via `FrameLimit::baseTargetFps()` while scaling `FrameLimit::targetFps()` for Reflex/XeLL limiters, and reads `BeamNGFramePacerEnabled` / `BeamNGFramePacerTargetFps` (`20–1000` base FPS) live from `settings.json` without restarting.

Together, these patches provide:

- reading Beam-FG settings from the configured BeamNG user folder or its Local AppData default;
- automatic DLSS-G, FidelityFX Frame Generation, or XeSS-FG selection from BeamNG's saved upscaler;
- dynamic enable and backend-aware multiplier selection;
- presentation-path adaptation for the Frame Generation swapchain;
- Steam Overlay and Steam Input passthrough while other known overlays remain blocked;
- automatic SDR/HDR presentation switching on DirectX based on Windows HDR and BeamNG's requested output;
- BeamNG shutdown signaling and targeted avoidance of unsafe late NGX calls;
- swapchain lifetime fixes identified during prototype testing.

The Vulkan patch deliberately uses the monolithic FidelityFX SDK 1.1.4 provider. Its swapchain lifecycle has been validated with BeamNG, while the newer split Vulkan loader uses a different lifecycle and caused a driver crash during BeamNG's startup resize. Vulkan support is therefore limited to the tested FidelityFX Frame Generation path. When DLSS, XeSS, or another unsupported mode is selected, Beam-FG clears its Frame Generation backend, does not install Vulkan presentation hooks, and leaves BeamNG's native SDR/HDR path untouched.

The DirectX FidelityFX loader/frame-generation runtime, the monolithic Vulkan FidelityFX runtime, and the Intel XeSS-FG/XeLL runtime distributed in `payload/Bin64/Beam-FG` come from the dependency set produced by this same pinned OptiScaler source. BeamNG's own upscaler DLLs remain untouched.

## Rebuilding

### Automated local test build

From a development checkout of the repository, open `Build Beam-FG Test Package.cmd`. The build downloads and caches the pinned upstream source, applies the Beam-FG naming normalization and renderer patches, compiles the Release x64 DLL, updates the payload manifest, and creates the final ZIP and SHA-256 file under `dist`. The development launcher and build script are intentionally not included in the distributed user ZIP.

The first build requires Git for Windows, internet access, and Visual Studio 2022 or Build Tools 2022 with the C++ workload. Downloaded sources and intermediate files remain under `.build-cache`, which is ignored by Git. Later builds reuse this cache. Use `scripts\build-native-release.ps1 -RefreshSource` to recreate it.

The build updates `payload/Bin64/dxgi.dll` and `payload/manifest.json` with the exact native binary placed in the test package. Commit those files only after the packaged build has been validated.

### Manual rebuild

```powershell
git clone --recursive https://github.com/optiscaler/OptiScaler.git BeamFGEngine-source
git -C BeamFGEngine-source checkout b19cfd29134ab9bc75d654b90f55fb05faca91b2
# Apply the BeamFGEngine naming normalization, then:
git -C BeamFGEngine-source apply ..\beam-fg-renderer.patch
git -C BeamFGEngine-source apply ..\xess-responsive-mask.patch
git -C BeamFGEngine-source apply ..\vulkan-frame-generation.patch
git -C BeamFGEngine-source apply ..\vulkan-output-guard.patch
git -C BeamFGEngine-source apply ..\vulkan-unsupported-passthrough.patch
git -C BeamFGEngine-source apply ..\vulkan-shutdown-boundary.patch
git -C BeamFGEngine-source apply ..\native-upscaler-inputs.patch
git -C BeamFGEngine-source apply ..\native-ffx-passthrough.patch
git -C BeamFGEngine-source apply ..\native-ffx-provider-query.patch
git -C BeamFGEngine-source apply ..\native-upscaler-timing-guard.patch
git -C BeamFGEngine-source apply ..\native-fsr-scrgb-and-frame-size.patch
git -C BeamFGEngine-source apply ..\beamng-041.patch
git -C BeamFGEngine-source apply ..\dlssg-hud-detection.patch
git -C BeamFGEngine-source apply ..\vram-leak-fixes.patch
git -C BeamFGEngine-source apply ..\beamng-dx12-renderpass-hudfix.patch
git -C BeamFGEngine-source apply ..\beamng-dx12-perf-and-fixes.patch
git -C BeamFGEngine-source apply ..\steam-overlay-enable.patch
git -C BeamFGEngine-source apply ..\beamng-frame-pacer.patch
```

Then build the x64 Release solution with Visual Studio and the dependencies documented by OptiScaler. The patch is distributed under the same GPLv3 terms as the modified work.

The published DLL must match the hash recorded in `payload/manifest.json`. A mismatch means the binary is not the one validated with the prototype.

