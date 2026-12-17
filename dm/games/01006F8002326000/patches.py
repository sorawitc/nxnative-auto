# Animal Crossing: New Horizons (01006F8002326000): the rewriter's patches of this game's own builds (dm/tools/patch_nso.py loads every profile's patches.py and applies those of a module's NSO build ID).
# nxnative-auto: upstream removed this file with the screen-shape patches (c04959938); this keeps only the Render scale stub, as FRAME_STEP, which also gives main the state page (+0x10 the factor).
import struct
from nso_asm import ADRP, B
# ---- nxnative-auto: Render scale (from raccoon-mortgage-simulator; appended so nothing above changes) ----
# DM_RENDER_SCALE (the launcher's Render scale; state +0x10, the float the loader writes, 1.0 by default). The screen-shape routine (main+0x1527ebc) divides the resolution table's entry
# (1920x1080 docked / 1280x720 handheld, in the screen's shape) by the framebuffer's size every frame into the 3D views' render scale (+0x4c8 / +0x4cc of the framework at
# [main+0x59ea928]), which the scene renderer sizes its buffers from. The stub at the scale's first store (main+0x1527f40) multiplies both by the host's factor when one is set, so the
# island's 3D renders at that fraction and the presentation scales it back up. The site is inside the routine's body, after screen_shape's own sites (0x1527f00, 0x1527f2c), so the factor
# applies whatever the screen's shape is. s2 / s4 are dead after main+0x1527f38 and s3 is live past the site: the factor goes in s4, the 1.0 constant in s2; x16 / x17 are free.
# 1.0 or an unset factor (0) leaves the game's size. 3.0.3 only (the build's FRAME_STEP entry)
def nxa_render_scale(ctx):
    here, emit, site, put, STATE = ctx.here, ctx.emit, ctx.site, ctx.put, ctx.state
    site(0x1527f40, '20c904bd')   # str s0, [x9, #0x4c8]
    start = here(); emit(ADRP(16, here(), STATE))
    for w in (0xbd401204,   # ldr s4, [x16, #0x10]   the host render scale (0 = unset)
              0x1e202088,   # fcmp s4, #0.0
              0x540000cd,   # b.le orig (+6)          unset (0): the game's own size
              0x1e2e1002,   # fmov s2, #1.0
              0x1e222080,   # fcmp s4, s2
              0x54000060,   # b.eq orig (+3)         1.0: the game's own size
              0x1e240800,   # fmul s0, s0, s4
              0x1e240821,   # fmul s1, s1, s4
              0xbd04c920):  # orig: str s0, [x9, #0x4c8]
        emit(w)
    emit(B(here(), 0x1527f44))
    put(0x1527f40, [B(0x1527f40, start)], "3D views' render scale x the host render scale (1.0 = the game's size)")
    ctx.render_scale = 1
FRAME_STEP = {
    'ff1d1c05670db6021c85b624a710b963': nxa_render_scale,   # 3.0.3 (v2228224) main
}
