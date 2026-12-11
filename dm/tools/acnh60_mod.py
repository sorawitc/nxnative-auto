#!/usr/bin/env python3
"""Animal Crossing: New Horizons' 60 fps (tmouh's SpeedFix v1.4.6, CC BY-NC 4.0) as a switchable ExeFS code mod (dm/tools/exefs_mods.py), so one iOS app offers it beside the other
code mods (Ultrawide): the NSP script's --acnh-speedfix-mod. scripts/prepare_acnh_60.py makes the same 60 fps as a separate variant (--acnh-speedfix); this reuses its pinned
digests and checks, and leaves it unchanged.
The mod folder is made from the SpeedFix checkout and this extraction's RomFS, never stored in the repository (the patched StaticParam.pack is game data):
  <out>/ACNH 60 FPS (SpeedFix)/exefs/<main build ID>.ips   the main patch for this build (its SHA-256 pinned by prepare_acnh_60.py); the mod's SDK edit is not used: the host's
                                                              display pacing replaces it (dm_env.txt)
  .../romfs/Pack/StaticParam.pack, romfs/Bcsv/...           the four timing files, each checked against its digest
  .../dm_toggle.txt                                         DM_ACNH60=1: the launcher's 60 fps (SpeedFix) switches it
  .../dm_env.txt                                            prepare_acnh_60.py's PACING, set by the host while the mod is on (loader.c code_mods_load)
Usage: acnh60_mod.py <SpeedFix checkout> <extracted version folder (ExeFS/, RomFS.img)> <out folder>"""
import shutil, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE)); sys.path.insert(0, str(HERE.parents[1] / 'scripts'))
import nso
import romfs as rfs
import prepare_acnh_60 as p60
NAME = 'ACNH 60 FPS (SpeedFix)'
TOGGLE = 'DM_ACNH60=1'
def main_build(extracted):
    return nso.load((Path(extracted) / 'ExeFS/main').read_bytes(), 'main').build_id[:16].hex().upper()
def make(speedfix, extracted, out):
    """The mod folder under out (made again each time; the inputs are pinned by digest). Returns out, a folder of mods for --exefs-mods"""
    speedfix, extracted, out = Path(speedfix), Path(extracted), Path(out)
    bid = main_build(extracted)
    if bid not in p60.MAIN_PATCHES: raise ValueError(f'no 60 fps SpeedFix for Animal Crossing main build {bid}')
    ips = p60.checked(speedfix / 'switch/atmosphere/exefs_patches/ACNH_60FPS_SpeedFix' / f'{bid}.ips', p60.MAIN_PATCHES[bid])
    rom = rfs.Path(extracted / 'RomFS.img')
    pack = bytearray(p60.checked(rom / p60.PACK, p60.PACK_ORIGINAL))
    for offset, data in p60.records(p60.checked(speedfix / 'pack/StaticParam.pack.ips', p60.PACK_PATCH), b'PATCH', b'EOF'):
        if offset + len(data) > len(pack): raise ValueError(f'StaticParam.pack record at {offset:#x} is outside the file')
        pack[offset:offset + len(data)] = data
    if p60.sha256(pack).hexdigest() != p60.PACK_60: raise ValueError('unexpected patched StaticParam.pack SHA-256')
    mod_rom = speedfix / f'switch60/atmosphere/contents/{p60.GAME}/romfs'
    files = {name: p60.checked(mod_rom / name, digest) for name, digest in p60.BCSV.items()}
    files[p60.PACK] = bytes(pack)
    tmp = out.with_name(out.name + '.partial'); shutil.rmtree(tmp, ignore_errors=True)
    mod = tmp / NAME
    (mod / 'exefs').mkdir(parents=True)
    (mod / 'exefs' / f'{bid}.ips').write_bytes(ips)
    for name, data in files.items():
        dst = mod / 'romfs' / name; dst.parent.mkdir(parents=True, exist_ok=True); dst.write_bytes(data)
    (mod / 'dm_toggle.txt').write_text(TOGGLE + '\n')
    (mod / 'dm_env.txt').write_text(''.join(f'{k}={v}\n' for k, v in p60.PACING.items()))
    shutil.rmtree(out, ignore_errors=True); tmp.rename(out)
    return out
def verify(patched_bin, out):
    """As prepare_acnh_60.py checks its variant: every SpeedFix record still in the rewritten copy (the rewriter may not change any of them). ValueError otherwise"""
    ips = next((Path(out) / NAME / 'exefs').glob('*.ips'))
    with open(patched_bin, 'rb') as f:
        for offset, data in p60.records(ips.read_bytes(), b'IPS32', b'EEOF'):
            f.seek(offset - 0x100)
            if f.read(len(data)) != data: raise ValueError(f'the rewriter changed a SpeedFix record at {offset - 0x100:#x}')
if __name__ == '__main__':
    if len(sys.argv) != 4: sys.exit(__doc__.split('Usage: ')[1])
    try: print(make(*sys.argv[1:]))
    except (OSError, ValueError) as e: sys.exit(f'[RED] {e}')
