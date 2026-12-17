#!/usr/bin/env python3
"""Build the Xcode project from the shared Android and Apple sources."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

ios = Path(__file__).resolve().parent
root = ios.parent
android = root / "app/src/main"
output = ios / "Generated"
output.mkdir(exist_ok=True)
shaders = (android / "java/ch/lkmc/goo/engine/gl/GlShaders.kt").read_text()
sources = dict(re.findall(r'const val (\w+) = """(.*?)"""', shaders, re.S))
if set(sources) != {"QUAD_VERT", "WARP_VERT", "STAMP_FRAG", "WARP_FRAG"}:
    raise ValueError("Review Android shader names before regenerating")
for name, source in sources.items():
    (output / (name.lower() + ".glsl")).write_text(source)

for locale, suffix in [("en", ""), ("zh-Hans", "-b+zh+Hans")]:
    folder = output / f"{locale}.lproj"
    folder.mkdir(exist_ok=True)
    strings = root / "macos/Sources/MeltoramaMac/Resources" / folder.name / "Localizable.strings"
    copy = subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(strings)])
    table = json.loads(copy)
    for key, value in table.items():
        if "this Mac" in key or "This Mac" in key:
            table[key] = value.replace("Mac", "iPhone")
    resources = ET.parse(android / f"res/values{suffix}/strings.xml")
    for node in resources.findall("string"):
        table[node.get("name")] = (node.text or "").replace(r"\'", "'").replace(r"\n", "\n")
    extra = json.loads((ios / "Strings.json").read_text())
    table.update({key: key if locale == "en" else value for key, value in extra.items()})
    def quote(text):
        return json.dumps(text, ensure_ascii=False)
    (folder / "Localizable.strings").write_text("".join(
        f"{quote(key)} = {quote(value)};\n" for key, value in sorted(table.items())))
    if locale == "zh-Hans":
        (folder / "InfoPlist.strings").write_text(
            '"NSCameraUsageDescription" = "拍摄照片以在 Meltorama 中进行变形。";\n'
            '"NSPhotoLibraryAddUsageDescription" = "将完成的照片和动画保存到照片图库。";\n')

# The launcher icon is the shared artwork master, drawn edge to edge into the
# opaque 1024 px square iOS requires; Icon.swift does that resample in sRGB.
catalog = output / "Assets.xcassets"
slot = catalog / "AppIcon.appiconset"
slot.mkdir(parents=True, exist_ok=True)
info = {"version": 1, "author": "xcode"}
(catalog / "Contents.json").write_text(json.dumps({"info": info}))
(slot / "Contents.json").write_text(json.dumps({"info": info, "images": [
    {"filename": "Icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]}))
subprocess.run(["swift", str(ios / "Icon.swift"), str(slot / "Icon.png")],
               input=(root / "macos/Artwork/MeltoramaIcon.png").read_bytes(), check=True)
shutil.copyfile(android / "res/drawable-nodpi/logo_wordmark.webp", output / "wordmark.webp")
build = (root / "app/build.gradle.kts").read_text()
os.environ["VERSION_NAME"] = re.search(r'versionName = "([^"]+)"', build).group(1)
os.environ["VERSION_CODE"] = re.search(r'versionCode = (\d+)', build).group(1)
subprocess.run(["xcodegen", "generate"], cwd=ios, check=True)
