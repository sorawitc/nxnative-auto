# Code mods for this port
Switchable ExeFS code mods (`dm/tools/exefs_mods.py`). Pass this folder to the NSP script with `--exefs-mods dm/games/01006F8002326000/mods`. Each mod folder has a `dm_toggle.txt` (`<setting>=<value>`) that names the launcher setting that switches it on. The build embeds a copy of each patched module for every combination, and the host maps the copy for the settings at Play (`loader.c` `code_mods`).

| Folder | Switched by | What it is |
|---|---|---|
| `ACNH Ultrawide (iPhone 19.5x9)/` | **Ultrawide** (`DM_ULTRAWIDE=1`) | The ACNH 3.0.3 21:9 Ultrawide v2 patch (MIT No Attribution), its target ratio changed from 43:18 to 19.5:9 for iPhone screens (noted at the top of its `.pchtxt`) |

For 60 fps use the NSP script's `--acnh-speedfix` instead (a separate IPA). It cannot be combined with `--exefs-mods`: the 60 fps variant rewrites `main` alone, and a mod's copy of `main` would run without it.
