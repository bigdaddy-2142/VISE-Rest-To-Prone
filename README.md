# VISE Rest to Prone · v1.1

An independent VISE add-on that replaces a long press of Circle (DualSense) / B (Xbox) with a native prone posture toggle. Quick crouch taps are preserved. No separate GTA6 Plus or ViceMenu installation is required.

## Download

[VISE Rest to Prone v1.1 — Controller Suppressor](VISE-Rest-To-Prone-V1.1-Controller-Suppressor.zip)

## Installation

1. Close the game completely.
2. Download and extract the ZIP into the VISE root (the folder containing `vise.ini`). Replace `plugins/rest-to-prone.asi` and `scripts/rest-to-prone.luau`.
3. Disable any other prone override, including the trainer's Restore Hold-Crouch Prone option.
4. Launch the game and press **F7 → Prone Mode**. **Replace Rest with Prone** is enabled by default.
5. While on foot in story mode, hold Circle/B for at least 0.25 seconds. Release, then hold again to stand.

## Controller shortcut suppressor

**F7 → Prone Mode → Suppress VISE controller hotkeys** is enabled by default. It stops L1+R1 / LB+RB opening the shared VISE Mods menu. F7 and ordinary controller actions remain available. The preference saves independently from the prone setting.

When Police Lights v2.2 is installed, its existing shared menu host controls this shortcut. The Prone Mode page indicates that Police Lights manages the binding; use the corresponding Police Lights toggle. Removing Police Lights restores Prone Mode's saved preference.

## Compatibility

- VISE Runner Bundle 1.0.0 / ABI 1.3 and UI kit v0.2.
- The native helper is restricted to its supported GTA VI 1.0.2.1 game build by an exact fingerprint guard.
- For offline story-mode use. No game files or VISE installation files are distributed.
- v1.1 updates only the Luau script. The native helper from the previous direct-posture build is unchanged.
- Offline mocked tests passed; live gameplay behavior of v1.1 has not been independently verified.

If the mod fails, check **Status** and **Last transition** in Prone Mode, and check `vise.log`. To uninstall, stand up, close the game, then remove the two installed files. Do not hot-swap the native plugin.

## Source and build

The source is in `scripts/` and `source/`. The prebuilt native plugin is in `plugins/`. The release archive also includes the source, native build script, and offline tests. See the original `README.txt` inside the ZIP for detailed compatibility and testing instructions.

This is an independent mod project; it is not affiliated with the game developer or VISE.
