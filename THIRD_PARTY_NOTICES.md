# Third-party notices

Beam-FG combines several independent projects. Their presence does not imply affiliation with or endorsement of Beam-FG.

## OptiScaler

- Project: <https://github.com/optiscaler/OptiScaler>
- Upstream base commit: `b19cfd29134ab9bc75d654b90f55fb05faca91b2`
- License: GNU GPL version 3
- Beam-FG renderer patches: `source/renderer/` (starting with `source/renderer/beam-fg-renderer.patch`)

The complete GPLv3 text is provided in `LICENSE`. Copyright remains with the OptiScaler authors and contributors.

## dlssg_for_sm86

- Project and author: <https://github.com/sdli1995/dlssg_for_sm86> by `sdli1995`
- Version integrated into Beam-FG: 0.4.0
- Project source: GNU GPL version 3, according to the upstream license and notice
- NVIDIA runtime and kernel images: separate third-party material not relicensed under the upstream GPLv3 license
- RTX 20/SM75 adaptation: credited upstream to `Coldwood1026`
- Upstream notice: <https://github.com/sdli1995/dlssg_for_sm86/blob/main/THIRD_PARTY_NOTICES.txt>

Beam-FG uses the proxy, runtime, SM75/SM86 backend, and kernel pack required by the RTX 20/30 profile. The optional custom XeSS-FG engine from this project is not included; Beam-FG uses Intel's XeSS-FG runtime through the OptiScaler integration instead.

Main files and hashes from the validated 0.4.0 package:

| File | SHA-256 |
| --- | --- |
| `d3d12.dll` | `cdc0437790b11e42df4d101fa981bc66473eb29685bbca5fcfee54b4faf01abf` |
| `runtime/nvngx_dlssg.dll` | `cadee1aa6db3907babdc3285da2aebc4553d92b89c38ba3eae8abd8bba1bea72` |
| `backend/sm86_backend.dll` | `8bcf433039bb3188af1d91ff3b3f48cc4004688ac77400893845d342fcc26d74` |
| `kernels/fg_kernels.dll` | `f2a41079c3b0ecebb4174d06d19bb6cc03f51d60b468333f13ca0c83420cf2ce` |

## NVIDIA Streamline and NGX

Streamline and NGX DLLs remain subject to NVIDIA's terms. They are loaded as separate components and are not relicensed by Beam-FG.

- Streamline : <https://github.com/NVIDIAGameWorks/Streamline>
- NVIDIA DLSS : <https://developer.nvidia.com/rtx/dlss>

## MFG Unlocker

- Project: <https://github.com/dashdogy/MFG-Unlocker>
- Integrated version: 1.7.1
- License: MIT (`licenses/MFGUnlocker_LICENSE.txt`)
- Packaged file: `Beam-FGMFG.asi`
- SHA-256: `5a389e6cad23b2b607e1dc224e9e86ee32d6ef46f0557b6c6f8137feadf0aa74`

The NativeRTX profile loads this component from Beam-FG's private plugin folder to provide Ada multi-frame capability and upstream BeamNG/pacing fixes. Its own interface is disabled; BeamNG's Beam-FG controls remain authoritative. RTX 20/30 keep their existing compatibility path.

## AMD FidelityFX

Beam-FG includes the DirectX 12 FidelityFX loader and Frame Generation provider, plus the monolithic FidelityFX SDK 1.1.4 Vulkan provider distributed with the pinned OptiScaler dependency set. They are loaded from Beam-FG's private runtime folder and do not replace BeamNG's FidelityFX files.

- Project: <https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK>
- Vulkan provider license copy: `licenses/FidelityFX_v1_LICENSE.md`
- License copy: `licenses/FidelityFX_v2_LICENSE.md`

| File | Version | SHA-256 |
| --- | --- | --- |
| `amd_fidelityfx_loader_dx12.dll` | `2.3.0.2740` | `e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb` |
| `amd_fidelityfx_framegeneration_dx12.dll` | `4.0.1.2740` | `e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6` |
| `amd_fidelityfx_vk.dll` | `1.0.1.41314` | `a1624cc4238fef046f30c4d80ce3f47be63fc5f5373f49e3ee9edb9960f54c78` |

## Intel XeSS Frame Generation and XeLL

Beam-FG includes Intel's XeSS Frame Generation and Xe Low Latency runtimes distributed with the pinned OptiScaler dependency set. BeamNG's own `libxess.dll` upscaler remains untouched.

- Project and documentation: <https://github.com/intel/xess>
- License copy: `licenses/XeSS_LICENSE.txt`

| File | Version | SHA-256 |
| --- | --- | --- |
| `libxess_fg.dll` | `1.3.1.78` | `ec5e0c65e075570c6ede72618bb666d0be0c2e10b2ea9762c0fe8cb8e375ab27` |
| `libxell.dll` | `1.3.2.10` | `d2030dcd694fda8f2ec7e044b13e6db8f0b56d4ba9113a5efad334e3f3ded8c7` |

## Other licenses

The DirectX, FidelityFX, and XeSS notices distributed with the upstream OptiScaler package are preserved in `licenses/`.

