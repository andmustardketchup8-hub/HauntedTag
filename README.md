# HAUNTED TAG — Quest 3 VR

A small, single-player VR chase prototype targeting Meta Quest 3.

## Included
- OpenXR Android export preset for 64-bit Quest devices.
- Two tracked spherical hand visuals.
- Arm-push movement: moving a hand while it is touching the world pushes the player in the opposite direction.
- A dark forest clearing with a few raised platforms.
- One stylized, non-graphic monster that chases the player.
- Automatic GitHub Actions APK build workflow.

## Cloud APK build
The project is configured for Godot 4.6.2 and the Godot OpenXR Vendors Meta plugin.

1. Open the **Actions** tab in this repository.
2. Select **Build HAUNTED TAG Quest APK**.
3. Press **Run workflow** and choose the `main` branch.
4. When the run succeeds, open that run and download the artifact named **HAUNTED_TAG_Quest3_APK**.
5. The APK is inside the downloaded artifact ZIP.

This repository uses GitHub Actions so the build runs on a hosted runner; a personal computer is not needed. A workflow started through the GitHub website is required for the first build because automated commits made by GitHub's app do not start another workflow run.

## Important notes
- This is a prototype and has not yet been tested inside a Quest headset.
- The movement is a custom Gorilla Tag-style arm-push implementation in Godot; it is not the Unity Another-Axiom package.
- The monster and map are generated from scripts with simple procedural shapes.
- This APK is a debug/test build intended for personal Quest testing, not a store release.

## Project files
- `project.godot` — Godot and OpenXR settings.
- `scenes/main.tscn` — main scene.
- `scripts/game.gd` — lighting, forest, spawning, and respawn.
- `scripts/player_rig.gd` — XR rig, ball hands, and arm-push locomotion.
- `scripts/monster.gd` — single monster chase behavior.
- `export_presets.cfg` — Quest 3 Android export settings.
- `.github/workflows/build-quest-apk.yml` — hosted APK build.
