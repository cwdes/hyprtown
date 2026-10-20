#!/usr/bin/env python3
"""Download the third-party assets listed in assets/manifest.json into assets/external/.

Textures, models and panoramas from Poly Haven, textures from ambientCG, the characters' archives, and the Nordic
world's ambient sounds (Freesound, CC0 only). The assets are CC0 and large, so they stay out of git; this script makes any checkout
complete again. Run it from the repository root, then let Godot import (open the editor,
or `godot --headless --path . --import`).

    python3 tools/fetch_assets.py            # fetch anything missing
    python3 tools/fetch_assets.py --verify   # re-check sizes/checksums of what is there

Textures listed under "mipmapped" (the Nordic world's) are imported as 3D textures: VRAM-compressed, with mipmaps,
normal maps as normal maps. Godot's importer only does that by itself for a texture the editor sees in a 3D
material; a headless import keeps them uncompressed with no mipmaps, which made the Nordic rock cost several
milliseconds a frame and shimmer at a distance. This script writes those settings into each one's .import file
(a new one, or an existing one it corrects), so the next import (tools/import_assets.sh) makes them so.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import sys
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "assets" / "manifest.json"
EXTERNAL = ROOT / "assets" / "external"
# Poly Haven asks API clients to identify themselves.
HEADERS = {"User-Agent": "Hyprtown-fetch-assets/1.0 (https://github.com/cwdes/hyprtown)"}
TEXTURE_MAPS = {"Diffuse": "diff", "nor_gl": "nor_gl", "arm": "arm"}
# Fetched too for the textures listed under "heights": the photograph's real relief, which the Nordic rock shader's
# layers meet by (DECISIONS 110).
HEIGHT_MAP = ("Displacement", "disp")
# ambientCG's maps in each material's zip (https://ambientcg.com, CC0), and what each is kept as.
AMBIENTCG_MAPS = {"Color": "diff", "NormalGL": "nor_gl", "Roughness": "rough", "AmbientOcclusion": "ao",
                  "Displacement": "disp"}


def get(url: str) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=120) as response:
        return response.read()


def fetch(url: str, target: Path, size: int | None = None, md5: str | None = None, verify: bool = False) -> bool:
    """Download to `target` unless an intact copy is already there. Returns True if downloaded."""
    if target.exists() and (size is None or target.stat().st_size == size):
        if not (verify and md5) or hashlib.md5(target.read_bytes()).hexdigest() == md5:
            return False
    data = get(url)
    if size is not None and len(data) != size:
        raise RuntimeError(f"{url}: expected {size} bytes, got {len(data)}")
    if md5 and hashlib.md5(data).hexdigest() != md5:
        raise RuntimeError(f"{url}: checksum mismatch")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    return True


def polyhaven(section: dict, verify: bool) -> int:
    count = 0
    textures = [(asset, resolution, False) for asset, resolution in section["textures"].items()]
    textures += [(asset, resolution, True) for asset, resolution in section.get("mipmapped", {}).items()]
    heights = set(section.get("heights", []))
    for asset, resolution, mipmapped in textures:
        files = json.loads(get(f"https://api.polyhaven.com/files/{asset}"))
        maps = dict(TEXTURE_MAPS)
        if mipmapped and asset in heights:
            maps[HEIGHT_MAP[0]] = HEIGHT_MAP[1]
        for key, suffix in maps.items():
            if key not in files:
                print(f"  {asset}: no {key} map, skipped")
                continue
            entry = files[key][resolution]["jpg"]
            target = EXTERNAL / "polyhaven" / "textures" / asset / f"{asset}_{suffix}_{resolution}.jpg"
            count += fetch(entry["url"], target, entry["size"], entry.get("md5"), verify)
            if mipmapped:
                import_as_3d(target, normal=suffix == "nor_gl")
    for asset, resolution in section.get("hdris", {}).items():
        files = json.loads(get(f"https://api.polyhaven.com/files/{asset}"))
        entry = files["hdri"][resolution]["hdr"]
        target = EXTERNAL / "polyhaven" / "hdris" / f"{asset}_{resolution}.hdr"
        count += fetch(entry["url"], target, entry["size"], entry.get("md5"), verify)
    for asset, resolution in section["models"].items():
        files = json.loads(get(f"https://api.polyhaven.com/files/{asset}"))
        if "gltf" not in files or resolution not in files["gltf"]:
            print(f"  {asset}: no glTF at {resolution}, skipped")
            continue
        gltf = files["gltf"][resolution]["gltf"]
        folder = EXTERNAL / "polyhaven" / "models" / asset
        count += fetch(gltf["url"], folder / Path(gltf["url"]).name, gltf["size"], gltf.get("md5"), verify)
        for relative, entry in gltf.get("include", {}).items():
            count += fetch(entry["url"], folder / relative, entry["size"], entry.get("md5"), verify)
    return count


# What a 3D texture is imported with (Godot's texture importer: VRAM-compressed, mipmapped; a normal map as one).
IMPORT_3D = {"compress/mode": "2", "mipmaps/generate": "true"}


def import_as_3d(texture: Path, normal: bool) -> None:
    """Writes 3D import settings into `texture`'s .import file: a new file Godot completes on import, or the
    existing one's [params] corrected (Godot reimports a texture whose settings changed)."""
    wanted = dict(IMPORT_3D)
    wanted["compress/normal_map"] = "1" if normal else "0"
    settings = texture.with_name(texture.name + ".import")
    if not settings.exists():
        lines = ["[remap]", "", 'importer="texture"', 'type="CompressedTexture2D"', "", "[params]", ""]
        lines += [f"{key}={value}" for key, value in wanted.items()]
        settings.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return
    text = settings.read_text(encoding="utf-8")
    lines = text.splitlines()
    for index, line in enumerate(lines):
        key = line.split("=", 1)[0]
        if key in wanted:
            lines[index] = f"{key}={wanted.pop(key)}"
    if wanted:
        lines += [f"{key}={value}" for key, value in wanted.items()]
    corrected = "\n".join(lines) + "\n"
    if corrected != text:
        settings.write_text(corrected, encoding="utf-8")
        print(f"  {texture.name}: imported as a 3D texture (mipmaps, VRAM compression)")


def ambientcg(section: dict) -> int:
    """ambientCG materials (CC0): each one's zip at the listed resolution, of which only AMBIENTCG_MAPS are kept, as
    assets/external/ambientcg/<id>/<id>_<map>_<resolution>.jpg, imported as 3D textures (mipmapped, VRAM-compressed)."""
    count = 0
    for asset, resolution in section.get("textures", {}).items():
        folder = EXTERNAL / "ambientcg" / asset
        targets = {suffix: folder / f"{asset}_{suffix}_{resolution.lower()}.jpg" for suffix in AMBIENTCG_MAPS.values()}
        if not all(target.exists() for target in targets.values()):
            url = f"https://ambientcg.com/get?file={asset}_{resolution}-JPG.zip"
            print(f"  {asset} from {url}")
            with zipfile.ZipFile(io.BytesIO(get(url))) as archive:
                for member in archive.namelist():
                    stem = Path(member).stem
                    for key, suffix in AMBIENTCG_MAPS.items():
                        if stem.endswith("_" + key):
                            folder.mkdir(parents=True, exist_ok=True)
                            targets[suffix].write_bytes(archive.read(member))
            count += 1
        for suffix, target in targets.items():
            if target.exists():
                import_as_3d(target, normal=suffix == "nor_gl")
    return count


def archives(entries: list[dict]) -> int:
    count = 0
    for entry in entries:
        folder = EXTERNAL / entry["into"]
        if folder.exists() and any(folder.iterdir()):
            continue
        print(f"  {entry['name']} from {entry['url']}")
        with zipfile.ZipFile(io.BytesIO(get(entry["url"]))) as archive:
            for member in archive.infolist():
                target = (folder / member.filename).resolve()
                if not target.is_relative_to(folder.resolve()):
                    raise RuntimeError(f"{entry['name']}: unsafe path {member.filename}")
            archive.extractall(folder)
        count += 1
    return count


def freesound(section: dict, verify: bool) -> int:
    """The Nordic world's ambient sounds (scripts/nordic/ambience.gd): each a CC0 recording's high-quality preview, by its
    page's licence when it was chosen (the manifest records it, its author and page), checked by size and checksum."""
    count = 0
    for name, entry in section["sounds"].items():
        if entry.get("license") != "CC0":
            raise RuntimeError(f"freesound {name}: only CC0 sounds are fetched ({entry.get('license')})")
        target = EXTERNAL / "freesound" / entry["file"]
        if fetch(entry["url"], target, entry["size"], entry["md5"], verify):
            print(f"  {entry['file']}: {entry['title']} by {entry['author']} (CC0, {entry['page']})")
            count += 1
    return count


# How the prints are imported: a 3D texture, mipmapped, no larger than a wall's view of it needs.
IMPORT_PRINT = {"compress/mode": "2", "mipmaps/generate": "true", "process/size_limit": "2048"}


def prints(section: dict, verify: bool) -> int:
    """Public-domain engravings for the interiors' walls (the owner's home, scripts/nordic/interiors/home_wing.gd): each
    a museum's CC0 photograph, checked by size and checksum, imported as a 3D texture no larger than 2048."""
    count = 0
    for name, entry in section.get("files", {}).items():
        if entry.get("license") != "CC0":
            raise RuntimeError(f"print {name}: only CC0 photographs are fetched ({entry.get('license')})")
        target = EXTERNAL / "prints" / entry["file"]
        if fetch(entry["url"], target, entry["size"], entry["md5"], verify):
            print(f"  {entry['file']}: {entry['title']}, {entry['artist']} ({entry['museum']}, CC0)")
            count += 1
        settings = target.with_name(target.name + ".import")
        if not settings.exists():
            lines = ["[remap]", "", 'importer="texture"', 'type="CompressedTexture2D"', "", "[params]", ""]
            lines += [f"{key}={value}" for key, value in IMPORT_PRINT.items()]
            settings.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return count


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--verify", action="store_true", help="checksum existing files too")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    print(f"Fetching assets into {EXTERNAL.relative_to(ROOT)}/ ...")
    downloaded = polyhaven(manifest["polyhaven"], args.verify) + ambientcg(manifest.get("ambientcg", {}))
    downloaded += archives(manifest["archives"])
    downloaded += freesound(manifest["freesound"], args.verify)
    downloaded += prints(manifest.get("prints", {}), args.verify)
    total = sum(p.stat().st_size for p in EXTERNAL.rglob("*") if p.is_file())
    print(f"Done: {downloaded} file(s) downloaded, {total / 1e6:.0f} MB in assets/external/.")
    if not (ROOT / "scenes" / "nordic_environment.scn").exists():
        print("Next, import them (tools/import_assets.sh), then build the world scene once:\n"
              "  godot --headless --path . --script tools/bake_environment.gd")
    return 0


if __name__ == "__main__":
    sys.exit(main())
