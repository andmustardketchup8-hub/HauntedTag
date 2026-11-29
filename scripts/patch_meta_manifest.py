#!/usr/bin/env python3
"""Apply Meta Horizon OS immersive-app manifest requirements to Godot's Gradle template."""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)
A = lambda name: f"{{{ANDROID}}}{name}"

root_dir = Path(sys.argv[1] if len(sys.argv) > 1 else "android/build")
manifests = sorted(root_dir.rglob("AndroidManifest.xml"))
if not manifests:
    raise SystemExit(f"No AndroidManifest.xml found under {root_dir}")

# Select the manifest that actually declares the MAIN launcher activity.
manifest_path = None
tree = None
manifest = None
application = None
for candidate in manifests:
    try:
        candidate_tree = ET.parse(candidate)
        candidate_root = candidate_tree.getroot()
        candidate_app = candidate_root.find("application")
        if candidate_app is None:
            continue
        has_main = any(
            "android.intent.action.MAIN" in [x.get(A("name")) for x in intent.findall("action")]
            for activity in candidate_app.findall("activity")
            for intent in activity.findall("intent-filter")
        )
        if has_main:
            manifest_path, tree, manifest, application = candidate, candidate_tree, candidate_root, candidate_app
            break
    except ET.ParseError:
        continue

if manifest_path is None:
    raise SystemExit("No AndroidManifest.xml containing a MAIN launcher activity found")
manifest.set(A("installLocation"), "auto")
application.set(A("debuggable"), "false")

def upsert_meta(parent, name, value):
    for item in parent.findall("meta-data"):
        if item.get(A("name")) == name:
            item.set(A("value"), value)
            return
    ET.SubElement(parent, "meta-data", {A("name"): name, A("value"): value})

upsert_meta(application, "com.oculus.supportedDevices", "quest2|questpro|quest3|quest3s|vrglasses")

feature = None
for item in manifest.findall("uses-feature"):
    if item.get(A("name")) == "android.hardware.vr.headtracking":
        feature = item
        break
if feature is None:
    feature = ET.Element("uses-feature")
    application_index = list(manifest).index(application)
    manifest.insert(application_index, feature)
feature.set(A("name"), "android.hardware.vr.headtracking")
feature.set(A("required"), "true")
feature.set(A("version"), "1")

launch_activity = None
for activity in application.findall("activity"):
    for intent in activity.findall("intent-filter"):
        actions = [x.get(A("name")) for x in intent.findall("action")]
        if "android.intent.action.MAIN" in actions:
            launch_activity = activity
            if not any(x.get(A("name")) == "com.oculus.intent.category.VR" for x in intent.findall("category")):
                ET.SubElement(intent, "category", {A("name"): "com.oculus.intent.category.VR"})
            break
    if launch_activity is not None:
        break

if launch_activity is None:
    raise SystemExit(f"No MAIN launcher activity found in {manifest_path}")

launch_activity.set(A("screenOrientation"), "landscape")
launch_activity.set(A("excludeFromRecents"), "true")
upsert_meta(launch_activity, "com.oculus.vr.focusaware", "true")

tree.write(manifest_path, encoding="utf-8", xml_declaration=True)
print(f"Patched Meta Quest manifest: {manifest_path}")
