// nxnative-auto: the island touch gamepad (DmIslandPad.m), a view of its own over DmGamepad.m's, for a profile with pad_theme.txt "island" (Animal Crossing: New Horizons).
// DmGamepad.m keeps everything else (physical controllers, keyboard, shake, the menu button, Tap mode) and calls these from a few marked lines.
#pragma once
#import <UIKit/UIKit.h>
#include <stdint.h>
#import "DmLayout.h"
#ifdef __cplusplus
extern "C" {
#endif
void dm_island_attach(UIView *pad);                    // dm_gamepad_view: adds the island view to the gamepad when the app's dm/pad_theme.txt says island
void dm_island_arrange(UIView *pad, DmLayout layout);  // dm_gamepad_arrange
void dm_island_reset(void);                            // dm_gamepad_reset / inactive: nothing stays held
void dm_island_state(uint64_t *buttons, int32_t axes[4]);   // publish(): the island's keys (DM_BTN_*) and sticks (lx, ly, rx, ry), ORed with the others
void dm_gamepad_publish(void);                         // DmGamepad.m: hand the merged state to the host again (after an island change)
#ifdef __cplusplus
}
#endif
