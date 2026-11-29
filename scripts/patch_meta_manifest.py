#!/usr/bin/env python3
"""Patch Godot's main Android manifest for Meta Quest immersive launch."""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ANDROID = "http://schemas.android.com/apk/res/android"
TOOLS = "http://schemas.android.com/tools"
ET.register_namespace("android", ANDROID)
ET.register_namespace("tools", TOOLS)
A = lambda name: f"{{{ANDROID}}}{name}"

root_dir = Path(sys.argv[1] if len(sys.argv) > 1 else "android/build")
manifest_path = root_dir / "src" / "main" / "AndroidManifest.xml"
if not manifest_path.is_file():
    candidates = list(root_dir.rglob("AndroidManifest.xml"))
    raise SystemExit("Main Android manifest not found. Found: " + ", ".join(map(str, candidates)))

tree = ET.parse(manifest_path)
manifest = tree.getroot()
application = manifest.find("application")
if application is None:
    raise SystemExit(f"No <application> in {manifest_path}")

manifest.set(A("installLocation"), "auto")
application.set(A("debuggable"), "false")

def upsert_meta(parent, name, value):
    for item in parent.findall("meta-data"):
        if item.get(A("name")) == name:
            item.set(A("value"), value)
            return
    ET.SubElement(parent, "meta-data", {A("name"): name, A("value"): value})

upsert_meta(application, "com.oculus.supportedDevices", "quest2|questpro|quest3|quest3s")

# Godot's source template may leave launcher filters for the export step to generate.
# Add the required categories to the real app activity so the final merged APK has them.
activities = application.findall("activity")
if not activities:
    raise SystemExit(f"No <activity> in {manifest_path}")
activity = next((a for a in activities if a.get(A("name"), "").endswith("GodotApp")), activities[0])
activity.set(A("screenOrientation"), "landscape")
activity.set(A("exported"), "true")
# Godot marks its activity as mergeOnlyAttributes in some templates. That prevents
# child metadata and intent categories from reaching the final APK manifest.
activity.attrib.pop(f"{{{TOOLS}}}node", None)
activity.attrib.pop(f"{{{TOOLS}}}replace", None)
upsert_meta(activity, "com.oculus.vr.focusaware", "true")
for item in activity.findall("meta-data"):
    if item.get(A("name")) == "com.oculus.vr.focusaware":
        item.set(A("required"), "true")

intent = None
for candidate in activity.findall("intent-filter"):
    actions = [x.get(A("name")) for x in candidate.findall("action")]
    if "android.intent.action.MAIN" in actions:
        intent = candidate
        break
if intent is None:
    intent = ET.SubElement(activity, "intent-filter")
if not any(x.get(A("name")) == "android.intent.action.MAIN" for x in intent.findall("action")):
    ET.SubElement(intent, "action", {A("name"): "android.intent.action.MAIN"})
for category in ("android.intent.category.LAUNCHER", "com.oculus.intent.category.VR"):
    if not any(x.get(A("name")) == category for x in intent.findall("category")):
        ET.SubElement(intent, "category", {A("name"): category})

feature = next((x for x in manifest.findall("uses-feature") if x.get(A("name")) == "android.hardware.vr.headtracking"), None)
if feature is None:
    feature = ET.Element("uses-feature")
    manifest.insert(list(manifest).index(application), feature)
feature.set(A("name"), "android.hardware.vr.headtracking")
feature.set(A("required"), "true")
feature.set(A("version"), "1")

tree.write(manifest_path, encoding="utf-8", xml_declaration=True)
print(f"Patched Meta Quest main manifest: {manifest_path}")
