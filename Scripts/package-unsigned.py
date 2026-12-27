#!/usr/bin/env python3
"""Package a compiled .app preserving modes. This is not a signed installable IPA."""
import json, uuid
import stat
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
app = root / ".build/DerivedData/Build/Products/Debug-iphoneos/CellUseDemo.app"
if not app.is_dir() or not (app / "CellUseDemo").is_file():
    raise SystemExit("Compiled CellUseDemo.app not found; run the macOS build first.")
# DeviceHub used dlopen, so checking only linked frameworks misses regressions.
# Xcode may put the app code in a debug dylib instead of the main executable.
for binary in [app / "CellUseDemo", *app.glob("*.dylib")]:
    data = binary.read_bytes()
    if b"AVConference.framework/" in data or b"DHAVConferenceReceiver" in data:
        raise SystemExit(f"Unexpected private AVConference receiver in {binary.name}")
output = root / ".build/cell-use-demo-unsigned.ipa"
output.unlink(missing_ok=True)
# These small color samples are the same files the installed app reads.
profiles = root / "Config/Arena"
names = ("ArenaHUD.bin", "ArenaNext.bin", "ArenaSamples.json", "ArenaRivals.json")
# Keep the sampled color channels reviewable as plain JSON in source control.
resources = {}
for name in names:
    source = (profiles / name).with_suffix(".json")
    resources[name] = bytes(json.loads(source.read_text())) if name.endswith(".bin") else source.read_bytes()
def require(condition, message):
    if not condition:
        raise SystemExit("Arena profile error: " + message)

def feature(data):
    return isinstance(data, list) and len(data) == 144 and all(type(v) is int and 0 <= v <= 255 for v in data)

hud = resources["ArenaHUD.bin"]
require(len(hud) >= 2160 and len(hud) % 432 == 0 and
        all(len(set(hud[i:i+432])) > 1 for i in range(0,len(hud),432)), "HUD anchors")
require(len(resources["ArenaNext.bin"]) == 144 and len(set(resources["ArenaNext.bin"])) > 1, "next card")
for name in names[2:]:
    cards = json.loads(resources[name])
    own = name == "ArenaSamples.json"
    require(len(cards) == 8 if own else 16 <= len(cards) <= 256, name)
    # RivalSample.id distinguishes poses such as Hog Rider#stride and
    # Hog Rider#swing. The hand still needs eight distinct card names.
    identities = set()
    for card in cards:
        require(card["name"].strip() and feature(card["feature"]), name)
        identity = card["name"].strip().lower()
        if not own and "variant" in card:
            variant = card["variant"]
            require(isinstance(variant, str) and variant.strip(), "empty rival variant")
            identity += "#" + variant.strip()
        require(identity not in identities, "duplicate card or rival variant")
        identities.add(identity)
        if own:
            uuid.UUID(card["id"])
            require(type(card["cost"]) is int and 1 <= card["cost"] <= 10 and
                    type(card["role"]) is int and 0 <= card["role"] <= 3, "card metadata")
            for key in ("alternate","ground","dimmed"):
                require(key not in card or feature(card[key]), key)
            require(all(feature(v) for v in card.get("dimmedForms", [])), "dimmed forms")
    if not own:
        require({"X-Bow", "Tesla", "Ranged attacker", "Goblins"} <= {c["name"] for c in cards},
                "missing defense references")
    if own:
        require(len({uuid.UUID(c["id"]) for c in cards}) == 8, "duplicate IDs")
for name, data in resources.items():
    (app / name).write_bytes(data)
temporary = output.with_suffix(".partial")
with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(app.rglob("*")):
        name = "Payload/CellUseDemo.app/" + path.relative_to(app).as_posix()
        if path.is_symlink():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(info, str(path.readlink()))
        elif path.is_file():
            archive.write(path, name)
with zipfile.ZipFile(temporary) as archive:
    require(archive.testzip() is None, "damaged IPA")
    for name, data in resources.items():
        entry = "Payload/CellUseDemo.app/" + name
        require(archive.namelist().count(entry) == 1 and archive.read(entry) == data, name)
temporary.replace(output)
print("PASS: verified all four arena profiles in the final IPA")
print(f"Unsigned archive created: {output.name}. Signing and developer-image readiness are separate steps.")
