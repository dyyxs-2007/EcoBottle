"""Blender script to generate double-walled glass bottle USDZs and interior volume JSONs.

Usage:
  blender -b -P generate_bottles.py -- --outdir /path/to/output
"""

import argparse
import json
import math
import os
import sys

import bpy
import bmesh

sys.path.insert(0, os.path.dirname(__file__))
import bottle_profiles


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def create_glass_material(name="EBGlassPBR"):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.96, 0.98, 0.97, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.04
        bsdf.inputs["IOR"].default_value = 1.51
        if "Transmission Weight" in bsdf.inputs:
            bsdf.inputs["Transmission Weight"].default_value = 0.96
        elif "Transmission" in bsdf.inputs:
            bsdf.inputs["Transmission"].default_value = 0.96
    return mat


def build_double_walled_bottle(data, segs=64):
    mesh = bpy.data.meshes.new(f"bottle_{data['bottle_type']}_mesh")
    obj = bpy.data.objects.new(f"bottle_{data['bottle_type']}", mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    scale = 0.01  # cm -> meters for USDZ / SceneKit

    inner = data["inner_profile_cm"]
    outer = data["outer_profile_cm"]
    base_thick = data["base_thickness_cm"]

    # Build closed cross-section loop (bottom outer center -> outer wall -> rim -> inner wall -> inner bottom center)
    ring_specs = []
    ring_specs.append((0.0, -base_thick, 0.0))
    for i, pt in enumerate(outer):
        v = i / max(1, len(outer) - 1)
        ring_specs.append((pt["r_cm"], pt["z_cm"], v))
    for i, pt in enumerate(reversed(inner)):
        v = 1.0 - (i / max(1, len(inner) - 1))
        ring_specs.append((pt["r_cm"], pt["z_cm"], v))
    ring_specs.append((0.0, 0.0, 0.0))

    rings = []
    for r_cm, z_cm, v_coord in ring_specs:
        if r_cm < 1e-5:
            vtx = bm.verts.new((0.0, 0.0, z_cm * scale))
            rings.append(([vtx], v_coord))
        else:
            ring_verts = []
            for s in range(segs):
                ang = (2.0 * math.pi * s) / segs
                x = r_cm * math.cos(ang) * scale
                y = r_cm * math.sin(ang) * scale
                ring_verts.append(bm.verts.new((x, y, z_cm * scale)))
            rings.append((ring_verts, v_coord))

    bm.verts.ensure_lookup_table()
    for idx in range(len(rings) - 1):
        r0, v0 = rings[idx]
        r1, v1 = rings[idx + 1]
        if len(r0) == 1 and len(r1) == segs:
            c = r0[0]
            for s in range(segs):
                s_next = (s + 1) % segs
                face = bm.faces.new((c, r1[s_next], r1[s]))
                for lp, u_val, vv in zip(face.loops, [(s + 0.5) / segs, (s + 1) / segs, s / segs], [v0, v1, v1]):
                    lp[uv_layer].uv = (u_val, vv)
        elif len(r0) == segs and len(r1) == 1:
            c = r1[0]
            for s in range(segs):
                s_next = (s + 1) % segs
                face = bm.faces.new((r0[s], r0[s_next], c))
                for lp, u_val, vv in zip(face.loops, [s / segs, (s + 1) / segs, (s + 0.5) / segs], [v0, v0, v1]):
                    lp[uv_layer].uv = (u_val, vv)
        elif len(r0) == segs and len(r1) == segs:
            for s in range(segs):
                s_next = (s + 1) % segs
                face = bm.faces.new((r0[s], r0[s_next], r1[s_next], r1[s]))
                uvs = [(s / segs, v0), ((s + 1) / segs, v0), ((s + 1) / segs, v1), (s / segs, v1)]
                for lp, uv in zip(face.loops, uvs):
                    lp[uv_layer].uv = uv

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    for poly in mesh.polygons:
        poly.use_smooth = True
    obj.data.materials.append(create_glass_material())
    return obj


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--outdir", required=True)
    args = parser.parse_args(argv)
    os.makedirs(args.outdir, exist_ok=True)

    for btype in ("sphere", "cylinder", "wine"):
        clear_scene()
        data = bottle_profiles.bottle_profile(btype)
        build_double_walled_bottle(data)

        usdz_path = os.path.join(args.outdir, f"bottle_{btype}.usdz")
        bpy.ops.wm.usd_export(filepath=usdz_path, export_materials=True, export_uvmaps=True)

        json_path = os.path.join(args.outdir, f"bottle_{btype}_volume.json")
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
        print(f"Exported {usdz_path} (volume={data['interior_volume_L']:.2f} L)")


if __name__ == "__main__":
    main()
