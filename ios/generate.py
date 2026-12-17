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

# Preserve the Android vector paths and gradient, with the adaptive mask's
# outer padding trimmed for the iOS squircle.
attr = "{http://schemas.android.com/apk/res/android}"
icon = ET.parse(android / "res/drawable/ic_launcher_foreground.xml")
svg = ['<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="13 13 82 82">',
       '<rect width="108" height="108" fill="#0B0E1C"/>']
for path in icon.findall("path"):
    gradient = path.find(".//gradient")
    if gradient is not None:
        coords = " ".join(f'{axis}{i}="{gradient.get(attr + end + axis.upper())}"'
                          for i, end in [(1, "start"), (2, "end")] for axis in "xy")
        svg.append(f'<defs><linearGradient id="rim" gradientUnits="userSpaceOnUse" {coords}>')
        for stop in gradient.findall("item"):
            svg.append('<stop offset="%s" stop-color="%s"/>' % (
                stop.get(attr + "offset"), stop.get(attr + "color")))
        svg.append('</linearGradient></defs>')
    svg.append('<path d="%s" fill="%s" opacity="%s"/>' % (
        path.get(attr + "pathData"), path.get(attr + "fillColor", "url(#rim)"),
        path.get(attr + "fillAlpha", "1")))
catalog = output / "Assets.xcassets"
slot = catalog / "AppIcon.appiconset"
slot.mkdir(parents=True, exist_ok=True)
info = {"version": 1, "author": "xcode"}
(catalog / "Contents.json").write_text(json.dumps({"info": info}))
(slot / "Contents.json").write_text(json.dumps({"info": info, "images": [
    {"filename": "Icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]}))
subprocess.run(["swift", str(ios / "Icon.swift"), str(slot / "Icon.png")],
               input="".join(svg + ["</svg>"]), text=True, check=True)
shutil.copyfile(android / "res/drawable-nodpi/logo_wordmark.webp", output / "wordmark.webp")
build = (root / "app/build.gradle.kts").read_text()
os.environ["VERSION_NAME"] = re.search(r'versionName = "([^"]+)"', build).group(1)
os.environ["VERSION_CODE"] = re.search(r'versionCode = (\d+)', build).group(1)
subprocess.run(["xcodegen", "generate"], cwd=ios, check=True)
