# HAUNTED TAG — Quest 3 prototype scaffold

This repository is the source-code starting point for a small, single-player horror VR prototype.

## Planned prototype
- Meta Quest 3 / Android target
- Gorilla Tag-style arm-swing movement using the official [Another-Axiom/GorillaLocomotion](https://github.com/Another-Axiom/GorillaLocomotion) source
- Two simple spherical hand visuals
- One non-graphic monster that follows the player
- A small dark forest level

## Important status
**This is not an APK and is not yet a complete Unity project.** These scripts are starter components only. A Unity project, XR/OpenXR rig, scene, NavMesh, imported GorillaLocomotion package, Android build settings, and a compatible build environment are still required before an installable Quest APK can be produced.

## Setup outline (Unity editor required)
1. Create a Unity 3D project with Android Build Support and Meta Quest/OpenXR support.
2. Import the official `GorillaLocomotion.unitypackage` from the linked Another-Axiom repository. Keep its MIT license and attribution.
3. Build the player rig as described in the GorillaLocomotion README. Assign the XR controller transforms to `Player.leftHandTransform` and `Player.rightHandTransform`, and assign the hand follower transforms.
4. Add `BallHandVisual` to an object in the scene. It reads the follower transforms from `GorillaLocomotion.Player.Instance` and creates two visible sphere hands.
5. Create a walkable forest floor and obstacles. Bake a NavMesh for the walkable area.
6. Add a monster object with a `NavMeshAgent` and `MonsterChase`; assign the player rig root as its target.
7. Test in-headset, then build Android (APK) from Unity.

## Scripts
- `Assets/HauntedTag/Scripts/BallHandVisual.cs`: creates and positions the two ball-hand visuals.
- `Assets/HauntedTag/Scripts/MonsterChase.cs`: makes one NavMesh monster follow the assigned player target.

No APK has been built or tested yet.
