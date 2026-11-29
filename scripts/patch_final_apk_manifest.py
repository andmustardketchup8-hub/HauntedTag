#!/usr/bin/env python3
"""Patch the *final decoded APK manifest* after Godot/Gradle manifest merging."""
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

apk = Path(sys.argv[1]).resolve()
keystore = Path(sys.argv[2]).resolve()
build_tools = Path(sys.argv[3]).resolve()
key_alias = sys.argv[4] if len(sys.argv) > 4 else "androiddebugkey"
store_password = sys.argv[5] if len(sys.argv) > 5 else "android"
key_password = sys.argv[6] if len(sys.argv) > 6 else store_password
if not apk.is_file() or not keystore.is_file():
    raise SystemExit("APK or signing keystore is missing")

ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)
A = lambda key: f"{{{ANDROID}}}{key}"

with tempfile.TemporaryDirectory(prefix="hauntedtag-apk-") as tmp:
    root = Path(tmp) / "decoded"
    unsigned = Path(tmp) / "unsigned.apk"
    aligned = Path(tmp) / "aligned.apk"
    subprocess.run(["apktool", "d", "-f", "-o", str(root), str(apk)], check=True)
    manifest_path = root / "AndroidManifest.xml"
    tree = ET.parse(manifest_path)
    manifest = tree.getroot()
    app = manifest.find("application")
    if app is None:
        raise SystemExit("Decoded APK has no application element")
    app.set(A("debuggable"), "false")

    def upsert_meta(parent, name, value, required=None):
        node = next((x for x in parent.findall("meta-data") if x.get(A("name")) == name), None)
        if node is None:
            node = ET.SubElement(parent, "meta-data")
        node.set(A("name"), name)
        node.set(A("value"), value)
        if required is not None:
            node.set(A("required"), required)

    upsert_meta(app, "com.oculus.supportedDevices", "quest2|questpro|quest3|quest3s")
    acts = app.findall("activity")
    if not acts:
        raise SystemExit("Decoded APK has no activity")
    activity = next((x for x in acts if x.get(A("name"), "").endswith("GodotApp")), acts[0])
    activity.set(A("screenOrientation"), "landscape")
    activity.set(A("excludeFromRecents"), "true")
    upsert_meta(activity, "com.oculus.vr.focusaware", "true", "true")

    main_filter = None
    for filt in activity.findall("intent-filter"):
        if any(a.get(A("name")) == "android.intent.action.MAIN" for a in filt.findall("action")):
            main_filter = filt
            break
    if main_filter is None:
        main_filter = ET.SubElement(activity, "intent-filter")
        ET.SubElement(main_filter, "action", {A("name"): "android.intent.action.MAIN"})
    for category in ("android.intent.category.LAUNCHER", "com.oculus.intent.category.VR"):
        if not any(c.get(A("name")) == category for c in main_filter.findall("category")):
            ET.SubElement(main_filter, "category", {A("name"): category})

    feature = next((x for x in manifest.findall("uses-feature") if x.get(A("name")) == "android.hardware.vr.headtracking"), None)
    if feature is None:
        feature = ET.Element("uses-feature")
        manifest.insert(list(manifest).index(app), feature)
    feature.set(A("name"), "android.hardware.vr.headtracking")
    feature.set(A("required"), "true")
    feature.set(A("version"), "1")
    manifest.set(A("installLocation"), "auto")
    tree.write(manifest_path, encoding="utf-8", xml_declaration=True)

    subprocess.run(["apktool", "b", str(root), "-o", str(unsigned)], check=True)
    subprocess.run([str(build_tools / "zipalign"), "-f", "-p", "4", str(unsigned), str(aligned)], check=True)
    subprocess.run([
        str(build_tools / "apksigner"), "sign", "--ks", str(keystore),
        "--ks-pass", "pass:" + store_password, "--key-pass", "pass:" + key_password,
        "--ks-key-alias", key_alias, "--out", str(apk), str(aligned)
    ], check=True)

# Verify the final, signed APK's decoded manifest (not the template).
dump = subprocess.run([str(build_tools / "aapt"), "dump", "xmltree", str(apk), "AndroidManifest.xml"],
                      check=True, capture_output=True, text=True).stdout
checks = {
    "focus-aware metadata": "com.oculus.vr.focusaware" in dump and "required" in dump and "true" in dump,
    "Quest VR category": "com.oculus.intent.category.VR" in dump,
    "landscape orientation": "screenOrientation" in dump and "landscape" in dump,
    "not debuggable": "debuggable" in dump and "0xffffffff" not in dump,
}
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + ": " + name)
if not all(checks.values()):
    raise SystemExit("Final APK manifest verification failed")
print("Patched and verified final APK:", apk)
