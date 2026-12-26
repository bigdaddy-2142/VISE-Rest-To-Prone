VISE REST TO PRONE v1.1 - CONTROLLER SUPPRESSOR + DIRECT NATIVE
================================================================
The original experimental build used the trainer's Hold-Crouch Prone branch. The user confirmed
that branch does not work, but the trainer's Toggle Prone posture does.
The direct-posture implementation removes executable patching and calls the same direct native
posture transition from the original trainer instead.

NEW IN V1.1
F7 -> Prone Mode -> Suppress VISE controller hotkeys (default ON).
This prevents LB+RB (Xbox) / L1+R1 (DualSense) from opening the
shared VISE Mods hub. F7 still opens the hub. Other F-key shortcuts,
ordinary controller actions, and Circle/B prone are unchanged by
this suppressor. It does not modify vise-menu.asi, the native
trainer, or stock VISE script libraries.

The suppressor is part of rest-to-prone.luau and works without
Police Lights. The preference is saved separately from prone.
If Police Lights v2.2 is also installed, its existing host takes
precedence to avoid duplicate hub bindings. Prone's status says
"Managed by Police Lights"; use Police Lights' corresponding toggle
to control the shared shortcut. Prone resumes its own saved preference
if Police Lights is removed. Older/unrecognized UI kits fall back
to stock registration without suppressing the shortcut.

INSTALL / UPDATE
1. Exit the game completely. Do not hot-swap the native helper.
2. Extract into the VISE root containing vise.ini, replacing BOTH:
     plugins/rest-to-prone.asi
     scripts/rest-to-prone.luau
   If updating from the previous Direct build, only the Luau file changed; the
   included ASI is byte-for-byte the same.
3. Disable the trainer's Cut Content Restore Hold-Crouch Prone option.
   Do not use another prone override at the same time. No GTA6 Plus
   or ViceMenu required. Stock VISE and Police Lights are unchanged.
4. Launch game. F7 -> Prone Mode -> Replace Rest with Prone.
   Default ON; the prior mod setting is retained.
5. Close the menu. Stand on flat ground in offline story mode.
   Tap Circle normally, or hold Circle for at least 0.25 seconds
   to request native prone. Release, then hold again to stand up.
   Xbox B is the same physical position.

The direct-posture implementation uses VISE's raw Circle recognition, plus the game's native
INPUT_DUCK suppression, only for the long hold (including the
release frame). A quick tap is unmodified. If your game maps Rest
to a separate control action, suppression may need further tracing.
The native transition is requested once per press and only when
the script can verify that the local player is alive, outside a
vehicle, not swimming or ragdolling, and its available menu checks
are clear. State and last transition are shown in the Prone Mode
page. The transition uses engine posture, not a looped animation.

If Rest still happens, open F7 -> Prone Mode and report both Status
and Last transition. Also provide vise.log if possible. The log
records Circle-down and whether INPUT_DUCK was active, native
transition acceptance, and any build or component lookup failures.
If Last transition never changes, the controller may not be
recognized by vise.input, or a native eligibility check may fail.

COMPATIBILITY
- VISE Runner Bundle 1.0.0 (ABI 1.3, Luau, stock UI kit).
- Supplied GTA VI 1.0.2.1 game image only. Exact fingerprint gate.
- No code-patching, no external trainer or modded VISE libraries.
- Runtime data enable flag and transient posture masks follow the
  original trainer. Stand up before disabling/unloading, so the
  enable flag can be restored safely. Removing files with game closed
  fully removes the mod; no save-game edits.
- Offline tests of the built PE and Lua input logic passed, including
  native parameter/flag checks and hold/release debounce. Actual game
  controller mapping and transitions are not verified live here.
  If it crashes, remove both files and restart completely.

The source/ directory is optional and contains the mod, builder,
and offline mocked tests. Do not copy it into the plugins folder.

V1.1 verification: original Lua prone tests pass. Cross-VM tests
using stock VISE UI kit v0.2 input and hub excerpts pass for both
event echo modes, keyboard F7, pad shortcut suppression, restoring
the shortcut, simultaneous input, navigation and Back, persistence,
unload, and coexistence with Police Lights in either load order.
No live game test was performed for this update.

To rerun tests under Linux with liblua5.4:
  python3 source/run_test.py
  VISE_TEST_UI_KIT=/path/to/ui_kit.luau \
  VISE_TEST_UI_INPUT=/path/to/ui_kit_input.luau \
  VISE_TEST_POLICE=/path/to/police-lights.luau \
  python3 source/run_test.py test_hub.lua
The hub test uses the unmodified VISE 1.0.0 stock kit and existing
Police Lights v2.2 script; neither is redistributed in this archive.
