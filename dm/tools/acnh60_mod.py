#!/usr/bin/env python3
"""Animal Crossing: New Horizons' 45 and 60 fps (tmouh's SpeedFix v1.4.6, CC BY-NC 4.0) as switchable ExeFS code mods (dm/tools/exefs_mods.py), so one iOS app offers them beside
the other code mods (Ultrawide): the NSP script's --acnh-speedfix-mod. scripts/prepare_acnh_60.py makes the 60 fps as a separate variant (--acnh-speedfix); this reuses its pinned
digests and checks for 60, pins the 45 fps files the same way here, and leaves that script unchanged.
Both mods are made from the SpeedFix checkout and this extraction's RomFS, never stored in the repository (the patched StaticParam.pack is game data):
  <out>/ACNH <rate> FPS (SpeedFix)/exefs/<main build ID>.ips   the main patch for this build; the mod's SDK edit is not used: the host's display pacing replaces it (dm_env.txt)
  .../romfs/Pack/StaticParam.pack, romfs/Bcsv/...               the four timing files of that rate, each checked against its digest
  .../dm_toggle.txt                                             DM_ACNH_SPEEDFIX=<rate>: the launcher's SpeedFix choice (off / 45 / 60) switches it; one setting, so the two are
                                                                never on together (exefs_mods.py makes no copy of main with both)
  .../dm_env.txt                                                prepare_acnh_60.py's PACING at that rate (DM_PRESENT_HZ), set by the host while the mod is on (loader.c code_mods_load)
Usage: acnh60_mod.py <SpeedFix checkout> <extracted version folder (ExeFS/, RomFS.img)> <out folder>"""
import shutil, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE)); sys.path.insert(0, str(HERE.parents[1] / 'scripts'))
import nso
import romfs as rfs
import prepare_acnh_60 as p60
VAR = 'DM_ACNH_SPEEDFIX'
# Per rate: the folder in the checkout of the main patches, the main patch digests by build, the StaticParam.pack patch and its result, the BCSV files' folder and digests.
# 60: prepare_acnh_60.py's own pins. 45: measured from the v1.4.6 checkout (bf46149) against 3.0.3's original StaticParam.pack (prepare_acnh_60.PACK_ORIGINAL)
RATES = {
    60: dict(ips_dir='switch/atmosphere/exefs_patches/ACNH_60FPS_SpeedFix', mains=p60.MAIN_PATCHES,
             pack_ips=('pack/StaticParam.pack.ips', p60.PACK_PATCH), pack_out=p60.PACK_60,
             bcsv_dir='switch60/atmosphere/contents/01006F8002326000/romfs', bcsv=p60.BCSV),
    45: dict(ips_dir='switch/atmosphere/exefs_patches/ACNH_45FPS_SpeedFix',
             mains={'FF1D1C05670DB6021C85B624A710B963': 'cc254cf5a2ba4351123ddca55c271cdd817f8733bc7e22b5f2d82140b769fe34'},
             pack_ips=('pack45/StaticParam45.pack.ips', 'ba5dcc8e8cc76073079ae5cf7b718b1e20268d124e747fc362955562631c469d'),
             pack_out='856b5c108e8f18a2bfef3dfffddcb46ac2b118269b9f20c710d6d3c96d69fc1d',
             bcsv_dir='switch45/atmosphere/contents/01006F8002326000/romfs',
             bcsv={'Bcsv/ItemNpcFtrActionParam.bcsv': '7ad0e4efdbb02635ce43ab1d43b16b2db30920d906a3e1278b3f0716edf39f2c',
                   'Bcsv/ItemNpcWherearenFtrActionParam.bcsv': '3502a60f848df33c2bcb99d0f89a0dd2933761778a478f857cf01da670904e6e',
                   'Bcsv/NpcInterest.bcsv': '00d79261acaa7821dc85f5f7bf8e46ecbd3ddaa9161592d7ba0a7ea58fd0cbce'}),
}
def name_of(rate): return f'ACNH {rate} FPS (SpeedFix)'
NAMES = {name_of(r): r for r in RATES}
def main_build(extracted):
    return nso.load((Path(extracted) / 'ExeFS/main').read_bytes(), 'main').build_id[:16].hex().upper()
def make_one(rate, speedfix, extracted, rom, bid, root):
    R = RATES[rate]
    if bid not in R['mains']: raise ValueError(f'no {rate} fps SpeedFix pinned for Animal Crossing main build {bid}')
    ips = p60.checked(speedfix / R['ips_dir'] / f'{bid}.ips', R['mains'][bid])
    pack = bytearray(p60.checked(rom / p60.PACK, p60.PACK_ORIGINAL))
    for offset, data in p60.records(p60.checked(speedfix / R['pack_ips'][0], R['pack_ips'][1]), b'PATCH', b'EOF'):
        if offset + len(data) > len(pack): raise ValueError(f'{rate} fps StaticParam.pack record at {offset:#x} is outside the file')
        pack[offset:offset + len(data)] = data
    if p60.sha256(pack).hexdigest() != R['pack_out']: raise ValueError(f'unexpected {rate} fps StaticParam.pack SHA-256')
    files = {name: p60.checked(speedfix / R['bcsv_dir'] / name, digest) for name, digest in R['bcsv'].items()}
    files[p60.PACK] = bytes(pack)
    mod = root / name_of(rate)
    (mod / 'exefs').mkdir(parents=True)
    (mod / 'exefs' / f'{bid}.ips').write_bytes(ips)
    for name, data in files.items():
        dst = mod / 'romfs' / name; dst.parent.mkdir(parents=True, exist_ok=True); dst.write_bytes(data)
    (mod / 'dm_toggle.txt').write_text(f'{VAR}={rate}\n')
    (mod / 'dm_env.txt').write_text(''.join(f'{k}={rate if k == "DM_PRESENT_HZ" else v}\n' for k, v in p60.PACING.items()))
def make(speedfix, extracted, out):
    """The 45 and 60 fps mod folders under out (made again each time; the inputs are pinned by digest). Returns out, a folder of mods for --exefs-mods"""
    speedfix, extracted, out = Path(speedfix), Path(extracted), Path(out)
    bid, rom = main_build(extracted), rfs.Path(extracted / 'RomFS.img')
    tmp = out.with_name(out.name + '.partial'); shutil.rmtree(tmp, ignore_errors=True); tmp.mkdir(parents=True)
    for rate in sorted(RATES): make_one(rate, speedfix, extracted, rom, bid, tmp)
    shutil.rmtree(out, ignore_errors=True); tmp.rename(out)
    return out
def verify(patched_bin, out, name):
    """As prepare_acnh_60.py checks its variant: every record of mod name's main patch still in the rewritten copy (the rewriter may not change any of them). ValueError otherwise"""
    ips = next((Path(out) / name / 'exefs').glob('*.ips'))
    with open(patched_bin, 'rb') as f:
        for offset, data in p60.records(ips.read_bytes(), b'IPS32', b'EEOF'):
            f.seek(offset - 0x100)
            if f.read(len(data)) != data: raise ValueError(f'the rewriter changed a {name} record at {offset - 0x100:#x}')
if __name__ == '__main__':
    if len(sys.argv) != 4: sys.exit(__doc__.split('Usage: ')[1])
    try: print(make(*sys.argv[1:]))
    except (OSError, ValueError) as e: sys.exit(f'[RED] {e}')
