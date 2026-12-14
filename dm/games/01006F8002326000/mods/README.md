# Code mods for this port
Switchable ExeFS code mods (`dm/tools/exefs_mods.py`). Pass this folder to the NSP script with `--exefs-mods dm/games/01006F8002326000/mods`. Each mod folder has a `dm_toggle.txt` (`<setting>=<value>`) that names the launcher setting that switches it on. The build embeds a copy of each patched module for every combination, and the host maps the copy for the settings at Play (`loader.c` `code_mods`).

| Folder | Switched by | What it is |
|---|---|---|
| `ACNH Ultrawide (iPhone 19.5x9)/` | **Ultrawide** (`DM_ULTRAWIDE=1`) | The ACNH 3.0.3 21:9 Ultrawide v2 patch (MIT No Attribution), its target ratio changed from 43:18 to 19.5:9 for iPhone screens (noted at the top of its `.pchtxt`) |

45 and 60 fps: `--acnh-speedfix-mod <tmouh/acnh-60fps v1.4.6 checkout>` adds SpeedFix at both rates as switchable code mods (`dm/tools/acnh60_mod.py` makes their folders from the checkout and this extraction's RomFS; they are never stored here). The launcher then offers **SpeedFix frame rate** (`DM_ACNH_SPEEDFIX`: Off, 45, 60) and **Ultrawide**: six copies of `main` go into the app (the two rates are one setting, so no copy has both). The separate 60 fps IPA of `--acnh-speedfix` cannot be combined with `--exefs-mods`.
