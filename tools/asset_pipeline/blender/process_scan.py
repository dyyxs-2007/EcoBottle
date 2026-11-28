"""Blender script to decimate Object Capture scans, bake high->low normals, and export USDZ.

Usage:
  blender -b -P process_scan.py -- --input scan.usdz --outdir out/ --max-tris 20000 --tex-size 2048
"""

import argparse
import json
import os
import sys

import bpy


def import_model(path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".usd", ".usda", ".usdc", ".usdz"):
        bpy.ops.wm.usd_import(filepath=path)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=path)
    elif ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    else:
        raise ValueError(f"Unsupported input format: {ext}")


def join_all_meshes():
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError("No mesh objects found in imported scan")
    bpy.ops.object.select_all(action="DESELECT")
    for obj in meshes:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    return bpy.context.view_layer.objects.active


def triangle_count(obj):
    return sum(max(1, len(p.vertices) - 2) for p in obj.data.polygons)


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--outdir", required=True)
    parser.add_argument("--max-tris", type=int, default=20000)
    parser.add_argument("--tex-size", type=int, default=2048)
    args = parser.parse_args(argv)

    os.makedirs(args.outdir, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import_model(args.input)

    high_obj = join_all_meshes()
    high_obj.name = "ScanHigh"
    orig_tris = triangle_count(high_obj)

    low_obj = high_obj.copy()
    low_obj.data = high_obj.data.copy()
    low_obj.name = os.path.splitext(os.path.basename(args.input))[0]
    bpy.context.collection.objects.link(low_obj)

    if orig_tris > args.max_tris:
        mod = low_obj.modifiers.new(name="Decimate", type="DECIMATE")
        mod.ratio = max(0.01, args.max_tris / float(orig_tris))
        bpy.context.view_layer.objects.active = low_obj
        bpy.ops.object.modifier_apply(modifier=mod.name)

    # Smart UV unwrap on low-poly mesh
    bpy.context.view_layer.objects.active = low_obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Prepare normal bake image on low-poly material
    low_obj.data.materials.clear()
    mat = bpy.data.materials.new(name=f"{low_obj.name}_Mat")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")

    norm_img = bpy.data.images.new(f"{low_obj.name}_normal", width=args.tex_size, height=args.tex_size)
    norm_tex = nodes.new("ShaderNodeTexImage")
    norm_tex.image = norm_img
    norm_tex.image.colorspace_settings.name = "Non-Color"
    nodes.active = norm_tex

    norm_map = nodes.new("ShaderNodeNormalMap")
    links.new(norm_tex.outputs["Color"], norm_map.inputs["Color"])
    links.new(norm_map.outputs["Normal"], bsdf.inputs["Normal"])
    low_obj.data.materials.append(mat)

    # Bake High -> Low normal map via Cycles
    bpy.context.scene.render.engine = "CYCLES"
    bpy.context.scene.cycles.samples = 16
    bpy.context.scene.render.bake.use_selected_to_active = True
    bpy.context.scene.render.bake.cage_extrusion = 0.02

    bpy.ops.object.select_all(action="DESELECT")
    high_obj.select_set(True)
    low_obj.select_set(True)
    bpy.context.view_layer.objects.active = low_obj
    bpy.ops.object.bake(type="NORMAL")

    norm_path = os.path.join(args.outdir, f"{low_obj.name}_normal.png")
    norm_img.filepath_raw = norm_path
    norm_img.file_format = "PNG"
    norm_img.save()

    # Remove high-poly before exporting low-poly USDZ
    bpy.data.objects.remove(high_obj, do_unlink=True)
    usdz_path = os.path.join(args.outdir, f"{low_obj.name}.usdz")
    bpy.ops.wm.usd_export(filepath=usdz_path, export_materials=True, export_uvmaps=True)

    meta = {
        "name": low_obj.name,
        "original_triangles": orig_tris,
        "final_triangles": triangle_count(low_obj),
        "tex_size": args.tex_size,
        "bbox_dimensions_m": [round(float(v), 5) for v in low_obj.dimensions],
        "usdz_path": usdz_path,
        "normal_map_path": norm_path,
    }
    meta_path = os.path.join(args.outdir, f"{low_obj.name}_meta.json")
    with open(meta_path, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
    print(f"Processed {low_obj.name}: {orig_tris} -> {meta['final_triangles']} tris")


if __name__ == "__main__":
    main()
