#!/usr/bin/env python3
"""
Download curated CC0 Poly Haven PBR textures, HDRI, and 3D photogrammetry models
for the EcoBottle Concept C (Wabi-Sabi Kyoto Woodland Timber Pavilion) Blender pipeline.

All assets are CC0 (Public Domain) from https://polyhaven.com via the official API.
Raw downloads are cached outside the git repo (default: --cache-dir) so the repository
only ever tracks clean baked/exported runtime assets.
"""

import argparse
import concurrent.futures
import json
import os
import sys
import urllib.request
from pathlib import Path

API_BASE = "https://api.polyhaven.com"
UA = {"User-Agent": "EcoBottleAssetPipeline/1.0"}

TEXTURES = {
    "american_walnut_veneer": "2k",
    "oak_wood_planks": "2k",
    "clay_plaster": "2k",
    "slab_tiles": "2k",
    "stone_tiles_02": "2k",
    "concrete_floor_02": "2k",
    "hessian_230": "2k",
    "forrest_ground_01": "2k",
    "mossy_rock": "2k",
    "ganges_river_pebbles": "2k",
    "chinese_cedar_bark": "2k",
}

HDRIS = {
    "forest_slope": "2k",
    "blau_river": "2k",
}

# 1k glTF models keep triangles/textures crisp while fast to download & bake on M1
MODELS = {
    "rock_moss_set_01": "1k",
    "rock_moss_set_02": "1k",
    "fern_02": "1k",
    "fir_sapling_medium": "1k",
    "tree_small_02": "1k",
    "searsia_lucida": "1k",
    "wicker_basket_01": "1k",
    "potted_plant_01": "1k",
    "potted_plant_02": "1k",
    "potted_plant_04": "1k",
    "ceramic_vase_01": "1k",
    "ceramic_pot": "1k",
}


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dst: Path) -> str:
    if dst.exists() and dst.stat().st_size > 0:
        return f"cached: {dst.name}"
    dst.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(url, headers=UA)
    tmp = dst.with_suffix(dst.suffix + ".part")
    with urllib.request.urlopen(req, timeout=60) as resp, open(tmp, "wb") as f:
        while True:
            chunk = resp.read(65536)
            if not chunk:
                break
            f.write(chunk)
    tmp.replace(dst)
    return f"downloaded: {dst.name} ({dst.stat().st_size // 1024} KB)"


def collect_texture_jobs(cache: Path) -> list:
    jobs = []
    for asset_id, res in TEXTURES.items():
        files = fetch_json(f"{API_BASE}/files/{asset_id}")
        out_dir = cache / "textures" / asset_id
        for map_key in ("Diffuse", "nor_gl", "Rough", "AO", "arm", "Displacement"):
            entry = files.get(map_key)
            if not isinstance(entry, dict):
                continue
            res_dict = entry.get(res) or entry.get("1k")
            if not isinstance(res_dict, dict):
                continue
            fmt_entry = res_dict.get("jpg") or res_dict.get("png")
            if not isinstance(fmt_entry, dict) or "url" not in fmt_entry:
                continue
            url = fmt_entry["url"]
            ext = Path(url).suffix or ".jpg"
            jobs.append((url, out_dir / f"{asset_id}_{map_key.lower()}{ext}"))
    return jobs


def collect_hdri_jobs(cache: Path) -> list:
    jobs = []
    for asset_id, res in HDRIS.items():
        files = fetch_json(f"{API_BASE}/files/{asset_id}")
        hdri = files.get("hdri", {}).get(res, {})
        fmt_entry = hdri.get("hdr") or hdri.get("exr")
        if fmt_entry and "url" in fmt_entry:
            url = fmt_entry["url"]
            ext = Path(url).suffix or ".hdr"
            jobs.append((url, cache / "hdris" / f"{asset_id}_{res}{ext}"))
    return jobs


def collect_model_jobs(cache: Path) -> list:
    jobs = []
    for asset_id, res in MODELS.items():
        files = fetch_json(f"{API_BASE}/files/{asset_id}")
        gltf_node = files.get("gltf", {}).get(res, {}).get("gltf")
        if not gltf_node:
            # Fallback to 2k if 1k not present
            gltf_node = files.get("gltf", {}).get("2k", {}).get("gltf")
        if not gltf_node or "url" not in gltf_node:
            print(f"[WARN] No gltf found for {asset_id}", file=sys.stderr)
            continue
        out_dir = cache / "models" / asset_id
        main_url = gltf_node["url"]
        jobs.append((main_url, out_dir / Path(main_url).name))
        for rel_path, inc in (gltf_node.get("include") or {}).items():
            if isinstance(inc, dict) and "url" in inc:
                jobs.append((inc["url"], out_dir / rel_path))
    return jobs


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--cache-dir",
        default="/Users/dyyxs/.gemini/antigravity/brain/567749c6-8576-42a1-a5b3-1d335b7026a6/scratch/polyhaven_cache",
    )
    args = parser.parse_args()
    cache = Path(args.cache_dir)
    cache.mkdir(parents=True, exist_ok=True)

    print("Resolving Poly Haven CC0 manifests...")
    jobs = []
    jobs.extend(collect_texture_jobs(cache))
    jobs.extend(collect_hdri_jobs(cache))
    jobs.extend(collect_model_jobs(cache))
    print(f"Total files to ensure: {len(jobs)}")

    done = 0
    errors = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as ex:
        fut_map = {ex.submit(download_file, u, d): (u, d) for u, d in jobs}
        for fut in concurrent.futures.as_completed(fut_map):
            u, d = fut_map[fut]
            try:
                msg = fut.result()
                done += 1
                if done % 15 == 0 or done == len(jobs):
                    print(f"[{done}/{len(jobs)}] {msg}")
            except Exception as e:
                errors.append((u, str(e)))
                print(f"[ERR] {d.name}: {e}", file=sys.stderr)

    print(f"Finished: {done}/{len(jobs)} ok, {len(errors)} errors.")
    if errors:
        sys.exit(1)


if __name__ == "__main__":
    main()
