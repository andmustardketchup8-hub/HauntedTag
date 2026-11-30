# HAUNTED TAG — Quest 3 / 3S VR

A small multiplayer VR chase game for Meta Quest, built with Godot 4.6 and OpenXR. Flat-screen Windows and macOS builds are also exported (WASD + mouse).

## What's in the game
- **Avatar** — one original design shared by everything that shows a player: a smooth round head with two small eyes and two round hands, all in the same blue material. Built in `scripts/avatar_parts.gd`; the local player, the mirror and every remote player use the same builder.
- **Arm-push movement** — moving a hand while it is touching the world pushes the player the opposite way. Hand motion is measured in tracking space, so the player's own movement never feeds back into the push.
- **Mirror** — a real planar mirror with an off-axis camera. It renders the actual avatar (no duplicate copies), so it is correct from any position. The mirror and its frame are on a render layer the mirror camera skips, so there is no mirror inside the reflection.
- **Forest** — textured ground, pine and oak trees (one draw call per tree type), rocks, bushes, a procedural blue sky, a single-cascade sun shadow, and light fog. Tree trunks are solid.
- **Multiplayer** — public rooms and private room codes over WebSocket. Each player sends head pose and both hand positions ~15×/s; remote avatars are smoothed on arrival.

## Cloud builds
The project is configured for Godot 4.6.2 and the Godot OpenXR Vendors Meta plugin. `.github/workflows/build-quest-apk.yml` runs on every push to `main` (and `claude/**` branches) and on manual dispatch. It:
1. Checks every GDScript for parse errors and runs the game scene headless for a few hundred frames, failing on script errors.
2. Builds the Quest APK, plus Windows and macOS exports.

Download the results from the run's artifacts: `HAUNTED_TAG_Quest3_APK`, `HAUNTED_TAG_Windows`, `HAUNTED_TAG_macOS`. The APK is a debug/test build for personal Quest testing.

## Multiplayer server
`server/` is a small Node.js WebSocket server (`render.yaml` deploys it to Render's free tier at `wss://haunted-tag-multiplayer.onrender.com`, set in `scripts/multiplayer_client.gd`).

- `cd server && npm install && npm test` starts the real server and runs 9 integration checks with real WebSocket clients.
- The free Render tier sleeps when idle and takes up to about a minute to wake. The client uses a 30 s handshake timeout and retries every 5 s, so the first connection after idle may take a little while.
- Redeploy the server after pulling this change so it relays head/hand poses. The new client still works against the old server (players show as a standing pose without hand tracking).

## Important notes
- Not yet tested inside a Quest headset. Mirror alignment, hand-push feel and frame rate need an on-device check.
- Physics is set to 90 Hz and matched to the headset refresh rate at startup.

## Project files
- `project.godot` — Godot, OpenXR and rendering settings.
- `scenes/main.tscn` — main scene.
- `scripts/game.gd` — lighting, forest, mirror, spawning, remote players.
- `scripts/player_rig.gd` — XR rig, hands, arm-push locomotion, desktop fallback.
- `scripts/avatar_parts.gd` — shared avatar builder and render layers.
- `scripts/remote_player.gd` — remote avatar with smoothing and name tag.
- `scripts/multiplayer_client.gd` — WebSocket client (autoload).
- `scripts/monster.gd`, `scripts/computer_station.gd`, `scripts/player_dummy.gd` — not spawned by the main scene at present.
- `server/` — room server and its tests.
- `export_presets.cfg` — Quest 3 Android, Windows and macOS export settings.
