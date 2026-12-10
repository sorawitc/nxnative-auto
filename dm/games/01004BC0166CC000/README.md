# CRISIS CORE –FINAL FANTASY VII– REUNION (`01004BC0166CC000`)

Update 1.0.4 (v262144) over the eShop base game; SDK 13.3.0 (`nnSdk-13_3_0-Release`). Square Enix, Unreal Engine 4.27 on its mobile renderer (`SF_GLSL_SWITCH` shaders), NVN. Modules `main`, `subsdk0` (NintendoSDK_movie, which `main` imports from; the opening and cutscene FMVs decode at 1280x720) and `sdk`. Plays on an iPad (Apple M3 GPU) at 60 fps (30 on the Switch) by the host's writes of Unreal's frame limits, in a 5 GB guest block.

Status: brought up on an iPad through LiveContainer (no Mac bring-up) — the opening FMV, a fresh save (`save commit #1`), and about 20 minutes of play (69,000 frames) with no red line: 60 fps steady state (`p99 16.67 ms`, dropped 0), footprint 2.13-2.36 GB, no audio underruns, clean suspend at the end (the player backgrounded the app). The IPA is built on Windows (`win/build_ipa_windows.py`); the build's bring-up is recorded in [Found on this game](#found-on-this-game).

## What it needs

| Setting | Where | Why |
|---|---|---|
| `fps_target 60` | [`game.tsv`](game.tsv), `hle_fpslock.c` | the host writes 60 into `t.MaxFPS` (main+0x96fdcc0) and 1 into `rhi.SyncInterval` (main+0x95a80e8), found by name (`dm/tools/ue_cvar.py`, the rewriter's `UE_CVAR` fixups); see [Frame rate](#frame-rate) |
| FMallocBinned3 constructor call cut: gate `OBS_UE_MALLOC` on `main+0xdb6680` (the constructor at `main+0xe15e04`, the vtable at `main+0x62b6c98`, the name getter's slot 19 = Unreal Engine 4.26 / 4.27) | the rewriter's engine-wide rule (`dm/tools/ue_malloc.py`), no build ID | the constructor reserves 37 GB of address space; the host's allocator runs Unreal's heap (`hle_uemalloc.c`); see [Memory](#memory) |
| Engine region given what the alias region has room for (4.06 GB): gate `OBS_UE_REGION` on the store of its size, reservation at `main+0xdb603c` in `nninitStartup` (`main+0xdb5be4`), `UE_REGION_RET 0xdb6040` | the rewriter's engine-wide rule (`dm/tools/ue_region.py`), no build ID; the host's room (`hle_svc.c`) | Unreal's `nninitStartup` reserves 62 GB by default |
| 5 GB guest block: `mem_reserve 0x140000000`, `mem_alias 0x118000000`, `mem_stack 0x10000000`, `app_pool 0x80000000`, `sys_resource 0x5000000` | `game.tsv` | the NPDM declares 80 MB of system resource (virtual address memory) and main sets a heap; 4.375 GB alias region + 256 MB stacks + the heap region. A provisional profile's old 64 GB Unreal guess is refused by iOS at launch ([Provisional Unreal profiles asked an iPhone for 64 GB](../../../docs/reference/memory.md#provisional-unreal-profiles-asked-an-iphone-for-64-gb)) |
| `depth_mode zero` | `game.tsv`, `pso_offline.py` | the game sets `nvnDeviceSetDepthMode` near = 0 (as D3D / Metal): vertex shaders use the `main0_z` entry |
| `DM_GUEST_FILE=1` | `Documents/env.txt` on the device | the guest block stays out of `phys_footprint`; with it the session held 2.13 GB of footprint in LiveContainer, whose signature had no Increased Memory Limit ([iOS ends the app once the guest's touched pages reach its memory limit](../../../docs/reference/memory.md#ios-ends-the-app-once-the-guests-touched-pages-reach-its-memory-limit)) |
| Community 60 fps patches exist but are not needed | `1.0.4.pchtxt` (main `44d207ea…`, `0x3020010`), `FPS.pchtxt` (sdk `2bf35192…`), an FPSLocker yaml | verified against the game's NSOs by build ID; the host's cvar writes (`fps_target 60`) do the same without patching the modules |

No `pad_layout` key: the iPhone gamepad starts in the 2D layout ([README](../../../README.md)).

## Frame rate

- **Current:** 60 fps (30 on the Switch). The shipping build caps Unreal at 30 (`t.MaxFPS 30`, `rhi.SyncInterval 2` — the present interval 2 the game asks for, which the log shows it switch: `[nvn] the game sets present interval 1 → 2`). The host writes 60 and 1 into the two console variables whenever the game sets them back (`hle_fpslock.c`, profile key `fps_target 60`; the log's `Unreal t.MaxFPS 30 → 60 fps (DM_FPS_TARGET)`). The launcher's **Frame rate** choice (30 / 60, `DM_FPS_TARGET`) takes it back to the game's 30 to save power.
- Unreal steps the game by the time that really passed. On the iPad at 60: `p99 16.67 ms`, dropped 0 over the last 300 frames of the session, CPU energy 8.9 mJ per frame.
- `UE_FIXED_RATE_PTR 0x96fd2f8` (GEngine's `FixedFrameRate`, +0x7a8, its `bUseFixedFrameRate` flag at +0x7a4) is registered by the rewriter (`dm/tools/ue_fixed_rate.py`); the game did not set `bUseFixedFrameRate` in the session, so the host left it alone (`Unreal fixed frame rate … left as the game sets it`).

## Memory

- **Resolved: a 64 GB reservation killed the app at launch.** A provisional profile from the NXNativeWindows survey gave the game the 64 GB Unreal block (`mem_reserve 0x1028000000`), and iOS refused one reservation above about 6 GB without the extended-virtual-addressing entitlement (`FATAL reserve guest AS (64.62 GiB, errno 12)` right after `>>> nnosInitialize`, LiveContainer's signature without Increased Memory Limit). Re-surveyed with this fork's `profile_guess.py` (no Unreal rule since [issue #2278](../../../docs/reference/memory.md#provisional-unreal-profiles-asked-an-iphone-for-64-gb)): the 5 GB block, and the rewriter's engine-wide cuts fit the engine into it — `Unreal's engine region: 62.00 GB asked, 4.06 GB of address space`.
- **Current: the allocator is the host's.** FMallocBinned3 would reserve 37 GB of the region; the rewriter's engine-wide cut (`dm/tools/ue_malloc.py`) removes its constructor call and the host gives the object its own allocator's vtable at the gate (`hle_uemalloc.c`; slot 19, the UE 4.26/4.27 layout). The log: `Unreal's allocator (FMallocBinned3 at 0x701000a000) runs on a host malloc zone`; its peak in the session was 0.25 GB (`[mem] Unreal heap (host malloc zone) up to 0.25 GB in use`).
- With `DM_GUEST_FILE=1` the 5 GB guest block is 5 unlinked sparse files (`[mem] guest memory: 5 files of 1.00 GB …`); the memstat's `guest` class charged 0 MiB, footprint peaked at 2.36 GB against 7.97 GB of room, and the files held 0.56 GB on disk at the end of 20 minutes (18.9 GB free).

## Shaders

- 22,108 unique keys for 1.0.4 (`shader_split.py`) from the two LZ4-compressed shader code archives in the paks: `ShaderArchive-CCFF7R_Chunk0-SF_GLSL_SWITCH.ushaderbytecode` (20,483 shaders) and `ShaderArchive-Global-SF_GLSL_SWITCH.ushaderbytecode` (2,186); `uepak.py` decodes LZ4 itself (no host run needed). The profile groups them as `global` and `game` (`shader_groups`). Vertex and pixel shaders combine per draw (Unreal's pipeline state), so every vertex shader is made to link with any pixel shader (`separable_pairs`, `vs_pad`).
- One shader loses a bindless textureBuffer access in the split (`[RED] lost without failing: 1 bindless accesses deleted in 1 shaders`, named in the build's `logs/dmsh_build.log`): the build goes on, and nothing in the 20-minute session reported the library missing.
- Compute kernels of the crowd system carry loops and are guarded by the chain's loop containment (`fa0b72598cb3cd02_b`, `60098bddaabc082a_b`, `713e65815e9359e8_b` in the log, 2-4 loop sites each): no `loop cap hit` was logged in the session.

## Services

- `subsdk0` is NintendoSDK_movie: the opening FMV decodes (1280x720, `type 3 output 4 mode 1`), audio renders through a local renderer (32 kHz upsampled to 48, 0 underruns in 222,000 callbacks).
- The DLC (`aoc0`, SOLDIER Materia Set, 2 entries) mounts and is reported as owned.

## Found on this game

- **A recursive `os_unfair_lock` abort at the first writable buffer image (resolved):** the app died at its first frames with no host log line — the iOS crash report (`.ips`) named `BUG IN CLIENT OF LIBPLATFORM: Trying to recursively lock an os_unfair_lock` on the `NVN queue replay` thread, in `encode_args_full`. The buffer-image binding branch (`b->rw || b->atom`) took `g_rmu` again while `encode_args_full` already held it for the whole binding loop. The game's crowd compute kernels bind a `texture3d<float, access::write>` (reflection `fa0b72598cb3cd02_b.json`), so the very first compute dispatch hit it. Fixed by reading the registry under the loop's own lock; upstream made the same fix in its `388d4f16` (nvn/geometry: track buffer image writes before CPU indirect reads), and the port here removes the inner lock only.
- Thermal state 2 (warm device) after about 19 minutes: frame windows with drops to p99 50 ms appear while the device throttles, recovering to p99 16.67 ms; the session's `Thermal frame cap` was off (`DM_THERMAL_CAP=0`).
- Submission latency: `submission ahead of target display p50 49.8 ms`, `game enqueue to target display p50 65.0 ms` — about three frames at 60 fps, the present pipeline's depth; unjudged against input feel.

## Open

- No Mac bring-up: the profile was made from the Windows pipeline straight into an iPad session (LiveContainer). The heap and address-region checks never ran on the Mac host (`heap estimate: … no heap check on Windows`), so `app_pool 0x80000000` is the Windows estimate, not a measured request.
- Battles, missions, DMW and long sessions past 20 minutes are untested; save/load across sessions is untested beyond the first commit.
- The base game (1.0.0, `main=c1389ee7fd1f1ae5…`) has no build row here: a pack of it would derive a profile without the 1.0.4 addresses (its community 60 fps pchtxt offsets differ, `0x301CDF0` versus 1.0.4's `0x3020010`), though every cut this profile relies on is engine-wide and build-independent.
