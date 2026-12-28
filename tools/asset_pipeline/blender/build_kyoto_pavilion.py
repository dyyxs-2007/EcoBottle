#!/usr/bin/env python3
"""
EcoBottle Asset Pipeline — Concept C: Wabi-Sabi Kyoto Woodland Timber Pavilion
Full 3D Architectural Interior + 100% True-3D Exterior Mountain Creek & Forest Valley

Modes:
  --mode preview : Builds the full 3D scene (with hero terrarium stand-in) and renders
                   high-craft Cycles Metal GPU proof shots for visual sign-off.
  --mode export  : Builds the runtime scene (no stand-in bottle), bakes Cycles GI/AO
                   lightmaps, decimates/optimizes meshes, and exports lightweight .usdz.
"""

import argparse
import glob
import math
import os
import random
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector


# ---------------------------------------------------------------------------
# Helpers: Material & Texture Loading
# ---------------------------------------------------------------------------

def load_image(path: str, colorspace: str = "sRGB"):
    if not path or not os.path.exists(path):
        return None
    img = bpy.data.images.load(path, check_existing=True)
    try:
        img.colorspace_settings.name = colorspace
    except Exception:
        pass
    return img


def find_tex(cache_dir: str, asset_id: str, suffix: str):
    base = os.path.join(cache_dir, "textures", asset_id)
    for ext in ("jpg", "png"):
        p = os.path.join(base, f"{asset_id}_{suffix}.{ext}")
        if os.path.exists(p):
            return p
    return None


def make_pbr_material(
    name: str,
    cache_dir: str,
    asset_id: str,
    uv_scale=(1.0, 1.0),
    tint=(1.0, 1.0, 1.0),
    hue=0.5,
    sat=1.0,
    val=1.0,
    rough_mult=1.0,
    rough_add=0.0,
    normal_strength=1.0,
    specular=0.45,
    ao_strength=0.65,
    use_box_proj=False,
):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (uv_scale[0], uv_scale[1], 1.0)
    nt.links.new(tc.outputs["Object" if use_box_proj else "UV"], mp.inputs["Vector"])

    def add_img(path, cs="sRGB"):
        if not path:
            return None
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = load_image(path, cs)
        if use_box_proj:
            node.projection = "BOX"
            node.projection_blend = 0.25
        nt.links.new(mp.outputs["Vector"], node.inputs["Vector"])
        return node

    diff_node = add_img(find_tex(cache_dir, asset_id, "diffuse"), "sRGB")
    arm_node = add_img(find_tex(cache_dir, asset_id, "arm"), "Non-Color")
    rough_node = add_img(find_tex(cache_dir, asset_id, "rough"), "Non-Color")
    ao_node = add_img(find_tex(cache_dir, asset_id, "ao"), "Non-Color")
    nor_node = add_img(find_tex(cache_dir, asset_id, "nor_gl"), "Non-Color")

    # Base color pipeline: Diffuse -> HSV -> Tint Multiply -> AO Multiply
    col_sock = None
    if diff_node:
        col_sock = diff_node.outputs["Color"]
        if abs(hue - 0.5) > 1e-4 or abs(sat - 1.0) > 1e-4 or abs(val - 1.0) > 1e-4:
            hsv = nt.nodes.new("ShaderNodeHueSaturation")
            hsv.inputs["Hue"].default_value = hue
            hsv.inputs["Saturation"].default_value = sat
            hsv.inputs["Value"].default_value = val
            nt.links.new(col_sock, hsv.inputs["Color"])
            col_sock = hsv.outputs["Color"]
        if tint != (1.0, 1.0, 1.0):
            mix_t = nt.nodes.new("ShaderNodeMix")
            mix_t.data_type = "RGBA"
            mix_t.blend_type = "MULTIPLY"
            mix_t.inputs["Factor"].default_value = 1.0
            mix_t.inputs["B"].default_value = (tint[0], tint[1], tint[2], 1.0)
            nt.links.new(col_sock, mix_t.inputs["A"])
            col_sock = mix_t.outputs["Result"]

        # Optional AO multiply from AO map or ARM.R
        ao_src = None
        if ao_node:
            ao_src = ao_node.outputs["Color"]
        elif arm_node:
            sep = nt.nodes.new("ShaderNodeSeparateColor")
            nt.links.new(arm_node.outputs["Color"], sep.inputs["Color"])
            ao_src = sep.outputs["Red"]
        if ao_src and ao_strength > 0.0:
            mix_ao = nt.nodes.new("ShaderNodeMix")
            mix_ao.data_type = "RGBA"
            mix_ao.blend_type = "MULTIPLY"
            mix_ao.inputs["Factor"].default_value = ao_strength
            nt.links.new(col_sock, mix_ao.inputs["A"])
            nt.links.new(ao_src, mix_ao.inputs["B"])
            col_sock = mix_ao.outputs["Result"]

        nt.links.new(col_sock, bsdf.inputs["Base Color"])

    # Roughness pipeline
    r_src = None
    if rough_node:
        r_src = rough_node.outputs["Color"]
    elif arm_node:
        sep_r = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(arm_node.outputs["Color"], sep_r.inputs["Color"])
        r_src = sep_r.outputs["Green"]

    if r_src:
        mr = nt.nodes.new("ShaderNodeMath")
        mr.operation = "MULTIPLY_ADD"
        mr.inputs[1].default_value = rough_mult
        mr.inputs[2].default_value = rough_add
        mr.use_clamp = True
        nt.links.new(r_src, mr.inputs[0])
        nt.links.new(mr.outputs["Value"], bsdf.inputs["Roughness"])
    else:
        bsdf.inputs["Roughness"].default_value = min(1.0, max(0.0, 0.7 * rough_mult + rough_add))

    # Normal pipeline
    if nor_node and normal_strength > 0.0:
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = normal_strength
        nt.links.new(nor_node.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def make_alpha_card_material(name: str, png_path: str, roughness=0.58, translucency=0.22, val=1.0, sat=1.0, aerial_mist=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.24

    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = load_image(png_path, "sRGB")

    # Hard crisp alpha cutoff (> 0.38): eliminates semi-transparent Cycles ray-trapping & matches iOS SceneKit!
    clip = nt.nodes.new("ShaderNodeMath")
    clip.operation = "GREATER_THAN"
    clip.inputs[1].default_value = 0.38
    nt.links.new(tex.outputs["Alpha"], clip.inputs[0])

    col_sock = tex.outputs["Color"]
    if abs(val - 1.0) > 1e-4 or abs(sat - 1.0) > 1e-4:
        hsv = nt.nodes.new("ShaderNodeHueSaturation")
        hsv.inputs["Saturation"].default_value = sat
        hsv.inputs["Value"].default_value = val
        nt.links.new(col_sock, hsv.inputs["Color"])
        col_sock = hsv.outputs["Color"]

    # Zero-cost photographic Kyoto mountain aerial perspective (soft sunlit mist fade beyond 10.5m!)
    if aerial_mist > 0.0:
        cam_d = nt.nodes.new("ShaderNodeCameraData")
        m_rng = nt.nodes.new("ShaderNodeMapRange")
        m_rng.inputs["From Min"].default_value = 10.5
        m_rng.inputs["From Max"].default_value = 21.0
        m_rng.inputs["To Min"].default_value = 0.0
        m_rng.inputs["To Max"].default_value = aerial_mist
        m_rng.clamp = True
        nt.links.new(cam_d.outputs["View Z Depth"], m_rng.inputs["Value"])
        mix_mist = nt.nodes.new("ShaderNodeMix")
        mix_mist.data_type = "RGBA"
        mix_mist.inputs["B"].default_value = (0.72, 0.80, 0.74, 1.0)
        nt.links.new(m_rng.outputs["Result"], mix_mist.inputs["Factor"])
        nt.links.new(col_sock, mix_mist.inputs["A"])
        col_sock = mix_mist.outputs["Result"]

    nt.links.new(col_sock, bsdf.inputs["Base Color"])

    if translucency > 0.0:
        transl = nt.nodes.new("ShaderNodeBsdfTranslucent")
        nt.links.new(col_sock, transl.inputs["Color"])
        mix_t = nt.nodes.new("ShaderNodeMixShader")
        mix_t.inputs["Fac"].default_value = translucency
        nt.links.new(bsdf.outputs["BSDF"], mix_t.inputs[1])
        nt.links.new(transl.outputs["BSDF"], mix_t.inputs[2])

        surf_sock = mix_t.outputs["Shader"]
        if aerial_mist > 0.0:
            # Subtle luminous mist veil on distant treetops so the valley glows like sunlit fog!
            em_mist = nt.nodes.new("ShaderNodeEmission")
            em_mist.inputs["Color"].default_value = (0.78, 0.85, 0.80, 1.0)
            em_mist.inputs["Strength"].default_value = 1.45
            cam_d2 = nt.nodes.new("ShaderNodeCameraData")
            m_rng2 = nt.nodes.new("ShaderNodeMapRange")
            m_rng2.inputs["From Min"].default_value = 11.2
            m_rng2.inputs["From Max"].default_value = 21.5
            m_rng2.inputs["To Min"].default_value = 0.0
            m_rng2.inputs["To Max"].default_value = aerial_mist * 0.60
            m_rng2.clamp = True
            nt.links.new(cam_d2.outputs["View Z Depth"], m_rng2.inputs["Value"])
            mix_em = nt.nodes.new("ShaderNodeMixShader")
            nt.links.new(m_rng2.outputs["Result"], mix_em.inputs["Fac"])
            nt.links.new(surf_sock, mix_em.inputs[1])
            nt.links.new(em_mist.outputs["Emission"], mix_em.inputs[2])
            surf_sock = mix_em.outputs["Shader"]

        transp = nt.nodes.new("ShaderNodeBsdfTransparent")
        mix_a = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(clip.outputs["Value"], mix_a.inputs["Fac"])
        nt.links.new(transp.outputs["BSDF"], mix_a.inputs[1])
        nt.links.new(surf_sock, mix_a.inputs[2])
        nt.links.new(mix_a.outputs["Shader"], out.inputs["Surface"])
    else:
        nt.links.new(clip.outputs["Value"], bsdf.inputs["Alpha"])
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    return mat


def make_glass_material(name: str, ior=1.48, roughness=0.02, reflect_strength=0.08):
    """Architectural thin optical glass: clean refraction + gentle Fresnel sky reflection without blocking light."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    transp = nt.nodes.new("ShaderNodeBsdfTransparent")
    transp.inputs["Color"].default_value = (0.985, 0.992, 0.988, 1.0)
    glossy = nt.nodes.new("ShaderNodeBsdfGlossy")
    glossy.inputs["Color"].default_value = (0.96, 0.99, 0.97, 1.0)
    glossy.inputs["Roughness"].default_value = roughness

    lw = nt.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.14
    math_r = nt.nodes.new("ShaderNodeMath")
    math_r.operation = "MULTIPLY"
    math_r.inputs[1].default_value = reflect_strength * 2.2
    nt.links.new(lw.outputs["Fresnel"], math_r.inputs[0])

    # Avoid casting opaque shadows from window glass panes into the pavilion!
    lp = nt.nodes.new("ShaderNodeLightPath")
    mix_g = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(math_r.outputs["Value"], mix_g.inputs["Fac"])
    nt.links.new(transp.outputs["BSDF"], mix_g.inputs[1])
    nt.links.new(glossy.outputs["BSDF"], mix_g.inputs[2])

    mix_s = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(lp.outputs["Is Shadow Ray"], mix_s.inputs["Fac"])
    nt.links.new(mix_g.outputs["Shader"], mix_s.inputs[1])
    nt.links.new(transp.outputs["BSDF"], mix_s.inputs[2])
    nt.links.new(mix_s.outputs["Shader"], out.inputs["Surface"])
    return mat


# ---------------------------------------------------------------------------
# Helpers: Geometry Builders
# ---------------------------------------------------------------------------

def get_collection(name: str, parent=None):
    col = bpy.data.collections.get(name)
    if not col:
        col = bpy.data.collections.new(name)
        (parent or bpy.context.scene.collection).children.link(col)
    return col


def add_beveled_box(name, size, location, rotation=(0, 0, 0), mat=None, bevel_w=0.0025, segs=2, col=None, uv_world_scale=1.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=min(bevel_w, min(size) * 0.35),
            offset_type="OFFSET",
            segments=segs,
            profile=0.5,
            affect="EDGES",
        )
    # Clean box-projected world-scale UVs so wood grain runs along longest axis
    uv_layer = bm.loops.layers.uv.verify()
    sx, sy, sz = size
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            v = loop.vert.co
            if az >= ax and az >= ay:
                u, w = v.x * uv_world_scale, v.y * uv_world_scale
                if sy > sx:
                    u, w = w, u
            elif ax >= ay:
                u, w = v.y * uv_world_scale, v.z * uv_world_scale
                if sz > sy:
                    u, w = w, u
            else:
                u, w = v.x * uv_world_scale, v.z * uv_world_scale
                if sz > sx:
                    u, w = w, u
            loop[uv_layer].uv = (u, w)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(location)
    obj.rotation_euler = Euler(rotation, "XYZ")
    if mat:
        obj.data.materials.append(mat)
    (col or bpy.context.scene.collection).objects.link(obj)
    return obj


def add_lathe_vessel(name, profile_rz, location, mat, radial_segs=36, col=None, scale=(1, 1, 1)):
    """Build a solid thick-walled lathe mesh from list of (r, z) points (outer + inner rim loop)."""
    bm = bmesh.new()
    rings = []
    n_prof = len(profile_rz)
    for r, z in profile_rz:
        ring = []
        for s in range(radial_segs):
            ang = 2.0 * math.pi * s / radial_segs
            ring.append(bm.verts.new((math.cos(ang) * r, math.sin(ang) * r, z)))
        rings.append(ring)

    uv_layer = bm.loops.layers.uv.verify()
    for i in range(n_prof - 1):
        v0 = i / max(1, n_prof - 1)
        v1 = (i + 1) / max(1, n_prof - 1)
        for s in range(radial_segs):
            sn = (s + 1) % radial_segs
            u0 = s / radial_segs
            u1 = (s + 1) / radial_segs
            try:
                f = bm.faces.new((rings[i][s], rings[i][sn], rings[i + 1][sn], rings[i + 1][s]))
                uvs = [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]
                for lp, uv in zip(f.loops, uvs):
                    lp[uv_layer].uv = uv
            except ValueError:
                pass

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(location)
    obj.scale = Vector(scale)
    if mat:
        obj.data.materials.append(mat)
    (col or bpy.context.scene.collection).objects.link(obj)
    return obj


def add_tube_along_points(name, pts, radii, mat, segs=10, col=None):
    bm = bmesh.new()
    rings = []
    uv_layer = bm.loops.layers.uv.verify()
    n_pts = len(pts)
    prev_n = None
    for i, pt in enumerate(pts):
        p = Vector(pt)
        if i == 0:
            tang = (Vector(pts[1]) - p).normalized()
        elif i == n_pts - 1:
            tang = (p - Vector(pts[i - 1])).normalized()
        else:
            tang = ((p - Vector(pts[i - 1])).normalized() + (Vector(pts[i + 1]) - p).normalized()).normalized()
        if prev_n is None:
            ref = Vector((0, 0, 1)) if abs(tang.z) < 0.85 else Vector((1, 0, 0))
            n_ax = tang.cross(ref).normalized()
        else:
            n_ax = (prev_n - tang * prev_n.dot(tang)).normalized()
        prev_n = n_ax
        b_ax = tang.cross(n_ax).normalized()
        r = radii[i] if isinstance(radii, (list, tuple)) else radii
        ring = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            v = p + (n_ax * math.cos(a) + b_ax * math.sin(a)) * r
            ring.append(bm.verts.new(v))
        rings.append(ring)

    for i in range(n_pts - 1):
        v0, v1 = i / max(1, n_pts - 1), (i + 1) / max(1, n_pts - 1)
        for s in range(segs):
            sn = (s + 1) % segs
            f = bm.faces.new((rings[i][s], rings[i][sn], rings[i + 1][sn], rings[i + 1][s]))
            for lp, uv in zip(f.loops, [(s / segs, v0), ((s + 1) / segs, v0), ((s + 1) / segs, v1), (s / segs, v1)]):
                lp[uv_layer].uv = uv

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    if mat:
        obj.data.materials.append(mat)
    (col or bpy.context.scene.collection).objects.link(obj)
    return obj


def import_gltf_prototypes(gltf_path: str, target_col, decimate_ratio=None, prefix=""):
    """Import a glTF file cleanly into target_col, returning list of mesh objects normalized to origin."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=gltf_path)
    new_objs = [o for o in bpy.data.objects if o not in before]
    meshes = []
    for o in new_objs:
        # Unlink from whatever collection gltf importer dropped them into
        for c in list(o.users_collection):
            c.objects.unlink(o)
        if o.type == "MESH":
            # Bake world transform into mesh and reset local transform
            o.data = o.data.copy()
            mat_w = o.matrix_world.copy()
            o.parent = None
            o.matrix_world = Matrix.Identity(4)
            o.data.transform(mat_w)
            # Re-center XY to mesh bottom-center so placement sits flush on ground!
            xs = [v.co.x for v in o.data.vertices]
            ys = [v.co.y for v in o.data.vertices]
            zs = [v.co.z for v in o.data.vertices]
            if xs:
                cx = 0.5 * (min(xs) + max(xs))
                cy = 0.5 * (min(ys) + max(ys))
                zmin = min(zs)
                o.data.transform(Matrix.Translation((-cx, -cy, -zmin)))
            target_col.objects.link(o)
            if decimate_ratio is not None and decimate_ratio < 0.99:
                mod = o.modifiers.new("Decim", "DECIMATE")
                mod.ratio = decimate_ratio
                bpy.context.view_layer.objects.active = o
                bpy.ops.object.modifier_apply(modifier=mod.name)
            if prefix:
                o.name = f"{prefix}_{o.name}"
            meshes.append(o)
        else:
            bpy.data.objects.remove(o, do_unlink=True)
    return meshes


def instance_mesh(proto_obj, name, location, rotation_euler, scale, col):
    inst = bpy.data.objects.new(name, proto_obj.data)
    inst.location = Vector(location)
    inst.rotation_euler = Euler(rotation_euler, "XYZ")
    inst.scale = Vector(scale) if isinstance(scale, (list, tuple, Vector)) else Vector((scale, scale, scale))
    col.objects.link(inst)
    return inst


# ---------------------------------------------------------------------------
# Mountain Valley Terrain Height Function (Shared Across Terrain, Rocks, Creek, Trees!)
# ---------------------------------------------------------------------------

def creek_center_x(y: float) -> float:
    """Meandering mountain creek centerline X as a function of Y (forward out rear window).
    Framed cleanly through the center-right rear sliding glass bay & curving past the right glass wall!"""
    if y >= 1.8:
        t = (y - 1.8) / 11.0
        return 1.35 - 0.68 * (1.0 - math.exp(-t * 1.9)) + 0.34 * math.sin(y * 0.58 - 0.4)
    else:
        return 1.35 + (1.8 - y) * 0.58 + 0.20 * math.sin(y * 0.6)


def creek_half_width(y: float) -> float:
    if y > 8.0:
        return 0.85
    elif y > 1.8:
        return 0.85 + (8.0 - y) * 0.11
    return 1.35


def water_surface_z(y: float) -> float:
    """Gentle mountain stream gradient descending from upper gorge (y=14) down past the pavilion (y=-3)."""
    base = -0.82 + max(0.0, (y - 1.5) * 0.055)
    step1 = 0.07 * (1.0 / (1.0 + math.exp(-(y - 4.2) * 2.4)))
    step2 = 0.08 * (1.0 / (1.0 + math.exp(-(y - 7.4) * 2.0)))
    return base + step1 + step2


def terrain_height(x: float, y: float) -> float:
    """Continuous 3D Kyoto mountain valley heightfield (Z in meters; pavilion floor = -0.68m)."""
    pad_dx = max(0.0, abs(x) - 1.38)
    pad_dy = max(0.0, abs(y + 0.14) - 1.48)
    pad_dist = math.hypot(pad_dx, pad_dy)
    pad_blend = min(1.0, max(0.0, (pad_dist - 0.05) / 0.80))
    pad_blend = pad_blend * pad_blend * (3.0 - 2.0 * pad_blend)

    # Organic mountain gorge: lush mossy cedar slope on LEFT (x < -1.5), gentle wooded rise on far RIGHT & upper valley
    left_hill = max(0.0, (-x - 1.45)) ** 1.15 * 0.30
    right_hill = max(0.0, (x - 3.85)) ** 1.12 * 0.20
    far_valley_rise = max(0.0, (y - 5.2)) * 0.095
    behind_rise = max(0.0, (-y - 2.4)) * 0.12

    undul = (
        0.13 * math.sin(x * 0.55 + 0.4) * math.cos(y * 0.48 - 0.3)
        + 0.065 * math.sin(x * 1.45 - y * 1.15)
        + 0.032 * math.cos(x * 2.9 + y * 2.6)
    )

    h_nat = -0.76 + left_hill + right_hill + far_valley_rise + behind_rise + undul

    # Carve meandering rocky creek channel cleanly below water_surface_z(y)
    cx = creek_center_x(y)
    hw = creek_half_width(y)
    dc = abs(x - cx)
    if dc < hw * 1.90:
        u = dc / hw
        if u < 1.0:
            bed_depth = 0.14 * (1.0 - u * u) + 0.03
            creek_z = water_surface_z(y) - bed_depth
            h_nat = min(h_nat, creek_z)
        else:
            t = (u - 1.0) / 0.90
            t = t * t * (3.0 - 2.0 * t)
            bank_z = water_surface_z(y) - 0.03 + 0.18 * t
            h_nat = bank_z * (1.0 - t) + h_nat * t

    return -0.84 * (1.0 - pad_blend) + h_nat * pad_blend


# ---------------------------------------------------------------------------
# 1. Build Interior Concept C Kyoto Woodland Timber Pavilion
# ---------------------------------------------------------------------------

def build_pavilion_interior(cache_dir: str, mats: dict, cols: dict, include_standin_bottle: bool, export_mode: bool = False):
    col_arch = cols["arch"]
    col_furn = cols["furn"]
    col_indoor_plants = cols["indoor_plants"]

    walnut_plank = mats["walnut_plank"]
    walnut_timber = mats["walnut_timber"]
    walnut_dark = mats["walnut_dark"]
    plaster = mats["plaster"]
    slate = mats["slate"]
    mortar = mats["mortar"]
    jute = mats["jute"]
    glass = mats["window_glass"]
    black_ceramic = mats["black_ceramic"]
    brass = mats["brass"]
    stoneware_oat = mats["stoneware_oat"]
    stoneware_umber = mats["stoneware_umber"]
    stoneware_clay = mats["stoneware_clay"]

    # Pavilion dimensions (Blender Z-up: +Y = out rear window, +X = right, +Z = up)
    room_hw = 1.28      # X in [-1.28, +1.28] (2.56m wide)
    rear_y = 1.10       # Rear glass wall (+Y)
    front_y = -1.42     # Behind viewer (-Y)
    center_y = 0.5 * (rear_y + front_y)  # -0.16
    depth_y = rear_y - front_y           # 2.52
    floor_z = -0.68
    knee_h = 0.44
    sill_z = floor_z + knee_h            # -0.24
    eave_z = 0.96
    glass_h = eave_z - sill_z            # 1.20

    # --- 1A. Real 3D Individual Beveled Kyoto Slate Flagstone Floor + Recessed Mortar Bed ---
    add_beveled_box(
        "Floor_Mortar_Bed",
        (room_hw * 2.08, depth_y + 0.12, 0.06),
        (0.0, center_y, floor_z - 0.036),
        mat=mortar,
        bevel_w=0.0,
        col=col_arch,
    )

    # Staggered ashlar rectangular slate tiles with real 3mm bevel joints!
    rng = random.Random(2026)
    tile_w, tile_l = 0.42, 0.30
    gap = 0.004
    bm_floor = bmesh.new()
    uv_layer = bm_floor.loops.layers.uv.verify()
    y_cur = front_y - 0.05
    row = 0
    while y_cur < rear_y + 0.08:
        x_shift = (row % 2) * (tile_w * 0.48)
        x_cur = -room_hw - 0.10 - x_shift
        while x_cur < room_hw + 0.15:
            tw = tile_w - gap
            tl = tile_l - gap
            cx = x_cur + tile_w * 0.5
            cy = y_cur + tile_l * 0.5
            if abs(cx) < room_hw + 0.22 and front_y - 0.20 < cy < rear_y + 0.20:
                th = 0.014 + rng.uniform(-0.0008, 0.0008)
                ret = bmesh.ops.create_cube(bm_floor, size=1.0)
                verts = ret["verts"]
                bmesh.ops.scale(bm_floor, vec=Vector((tw, tl, th)), verts=verts)
                edges = list({e for v in verts for e in v.link_edges})
                bmesh.ops.bevel(bm_floor, geom=edges, offset=0.0025, offset_type="OFFSET", segments=1, affect="EDGES")
                all_v = list({v for f in bm_floor.faces if any(vv in verts for vv in f.verts) for v in f.verts})
                # Re-select created tile faces via bounding check? Simpler: translate before bevel!
                # Actually let's use separate tiny bmesh per tile and join into one clean mesh!
            x_cur += tile_w
        y_cur += tile_l
        row += 1
    bm_floor.free()

    # Clean per-tile mesh assembly with randomized per-tile UV offset so zero repeating slate pattern!
    bm_slate = bmesh.new()
    uv_s = bm_slate.loops.layers.uv.verify()
    y_cur = front_y - 0.06
    row = 0
    while y_cur < rear_y + 0.08:
        x_shift = (row % 2) * (tile_w * 0.47)
        x_cur = -room_hw - 0.12 - x_shift
        while x_cur < room_hw + 0.18:
            cx = x_cur + tile_w * 0.5
            cy = y_cur + tile_l * 0.5
            if abs(cx) < room_hw + 0.20 and front_y - 0.18 < cy < rear_y + 0.18:
                tbm = bmesh.new()
                bmesh.ops.create_cube(tbm, size=1.0)
                th = 0.016 + rng.uniform(-0.0007, 0.0007)
                bmesh.ops.scale(tbm, vec=Vector((tile_w - gap, tile_l - gap, th)), verts=tbm.verts)
                bmesh.ops.bevel(tbm, geom=list(tbm.edges), offset=0.0022, offset_type="OFFSET", segments=1, affect="EDGES")
                bmesh.ops.translate(tbm, vec=Vector((cx, cy, floor_z - 0.008 + rng.uniform(-0.0004, 0.0004))), verts=tbm.verts)
                u_off = rng.uniform(0.0, 1.0)
                v_off = rng.uniform(0.0, 1.0)
                t_uv = tbm.loops.layers.uv.verify()
                for f in tbm.faces:
                    for lp in f.loops:
                        lp[t_uv].uv = ((lp.vert.co.x - cx) * 0.85 + u_off, (lp.vert.co.y - cy) * 0.85 + v_off)
                tmp_m = bpy.data.meshes.new("_tmp_tile")
                tbm.to_mesh(tmp_m)
                tbm.free()
                bm_slate.from_mesh(tmp_m)
                bpy.data.meshes.remove(tmp_m)
            x_cur += tile_w
        y_cur += tile_l
        row += 1

    slate_mesh = bpy.data.meshes.new("Pavilion_Slate_Floor")
    bm_slate.to_mesh(slate_mesh)
    bm_slate.free()
    for p in slate_mesh.polygons:
        p.use_smooth = False
    slate_obj = bpy.data.objects.new("Pavilion_Slate_Floor", slate_mesh)
    slate_obj.data.materials.append(slate)
    col_arch.objects.link(slate_obj)

    # Woven natural jute rug under the workbench (chunky coarse braided jute fibers!)
    add_beveled_box(
        "Floor_Jute_Rug",
        (1.62, 1.14, 0.012),
        (0.0, 0.08, floor_z + 0.006),
        mat=jute,
        bevel_w=0.005,
        segs=2,
        col=col_furn,
        uv_world_scale=0.95,
    )

    # --- 1B. 360° Wabi-Sabi Diatomaceous Plaster Knee Walls + Staggered Walnut Sliding Glass Doors ---
    def build_sliding_wall(prefix, span_len, center_xy, yaw_z):
        pivot = bpy.data.objects.new(f"{prefix}_Root", None)
        pivot.location = Vector((center_xy[0], center_xy[1], 0.0))
        pivot.rotation_euler = Euler((0.0, 0.0, yaw_z), "XYZ")
        col_arch.objects.link(pivot)

        def attach(o):
            o.parent = pivot
            return o

        # Hand-troweled matte warm sand diatomaceous plaster knee wall (44cm high, 11cm thick)
        attach(add_beveled_box(
            f"{prefix}_KneeWall",
            (span_len + 0.06, 0.11, knee_h),
            (0.0, 0.0, floor_z + knee_h * 0.5),
            mat=plaster,
            bevel_w=0.006,
            segs=2,
            col=col_arch,
            uv_world_scale=0.85,
        ))
        # Subtle recessed dark walnut sliding track & top header lintel
        attach(add_beveled_box(
            f"{prefix}_BotTrack",
            (span_len - 0.04, 0.072, 0.024),
            (0.0, -0.005, sill_z + 0.012),
            mat=walnut_dark,
            bevel_w=0.002,
            col=col_arch,
            uv_world_scale=1.2,
        ))
        attach(add_beveled_box(
            f"{prefix}_EaveBeam",
            (span_len + 0.14, 0.115, 0.088),
            (0.0, 0.0, eave_z + 0.040),
            mat=walnut_timber,
            bevel_w=0.004,
            col=col_arch,
            uv_world_scale=0.9,
        ))
        # Outer side jamb casings
        for s in (-1, 1):
            attach(add_beveled_box(
                f"{prefix}_Jamb_{s}",
                (0.038, 0.082, glass_h),
                (s * (span_len * 0.5 - 0.022), 0.0, sill_z + glass_h * 0.5),
                mat=walnut_timber,
                bevel_w=0.0025,
                col=col_arch,
                uv_world_scale=1.1,
            ))

        # Three wide staggered Japanese wooden sliding glass sashes (wide unobstructed central pane!)
        inner_span = span_len - 0.08
        center_w = inner_span * 0.36
        side_w = (inner_span - center_w) * 0.5 + 0.028
        sash_widths = [side_w, center_w + 0.030, side_w]
        sash_xs = [
            -inner_span * 0.5 + (inner_span - center_w) * 0.25,
            0.0,
            inner_span * 0.5 - (inner_span - center_w) * 0.25,
        ]
        sash_h = glass_h - 0.024
        sash_mid_z = sill_z + 0.020 + sash_h * 0.5
        stile_w, rail_h, sash_t = 0.028, 0.032, 0.026

        for idx in range(3):
            pw = sash_widths[idx]
            px = sash_xs[idx]
            py = 0.016 if idx == 1 else -0.014  # double-track stagger!
            for s in (-1, 1):
                attach(add_beveled_box(
                    f"{prefix}_Sash{idx}_Stile{s}",
                    (stile_w, sash_t, sash_h),
                    (px + s * (pw * 0.5 - stile_w * 0.5), py, sash_mid_z),
                    mat=walnut_timber,
                    bevel_w=0.002,
                    col=col_arch,
                    uv_world_scale=1.2,
                ))
            for r in (-1, 1):
                attach(add_beveled_box(
                    f"{prefix}_Sash{idx}_Rail{r}",
                    (pw, sash_t, rail_h),
                    (px, py, sash_mid_z + r * (sash_h * 0.5 - rail_h * 0.5)),
                    mat=walnut_timber,
                    bevel_w=0.002,
                    col=col_arch,
                    uv_world_scale=1.2,
                ))
            # Tiny recessed bronze sliding pull on outer stiles (exact Concept C craftsmanship!)
            if idx != 1:
                pull_x = px + (-1 if idx == 0 else 1) * (pw * 0.5 - stile_w * 0.5)
                attach(add_beveled_box(
                    f"{prefix}_Pull{idx}",
                    (0.008, 0.029, 0.044),
                    (pull_x, py, sash_mid_z - 0.06),
                    mat=walnut_dark,
                    bevel_w=0.001,
                    col=col_arch,
                ))

            # Individual clear glass pane per sash
            attach(add_beveled_box(
                f"{prefix}_Glass{idx}",
                (pw - stile_w * 1.8, 0.003, sash_h - rail_h * 1.8),
                (px, py, sash_mid_z),
                mat=glass,
                bevel_w=0.0,
                col=col_arch,
            ))

    build_sliding_wall("Wall_Rear",  room_hw * 2.0, (0.0, rear_y),    0.0)
    build_sliding_wall("Wall_Left",  depth_y,       (-room_hw, center_y), math.pi * 0.5)
    build_sliding_wall("Wall_Right", depth_y,       (room_hw, center_y), -math.pi * 0.5)
    build_sliding_wall("Wall_Front", room_hw * 2.0, (0.0, front_y),   math.pi)

    # Signature Concept C Rear-Left Diatomaceous Plaster Corner Pier + 3 Solid Walnut Corner Posts
    add_beveled_box(
        "Pier_RearLeft_Plaster",
        (0.115, 0.115, 1.72),
        (-room_hw + 0.015, rear_y - 0.015, floor_z + 0.86),
        mat=plaster,
        bevel_w=0.005,
        col=col_arch,
        uv_world_scale=0.85,
    )
    for cname, cx, cy in [
        ("Post_RearRight", room_hw - 0.01, rear_y - 0.01),
        ("Post_FrontLeft", -room_hw + 0.01, front_y + 0.01),
        ("Post_FrontRight", room_hw - 0.01, front_y + 0.01),
    ]:
        add_beveled_box(cname, (0.088, 0.088, 1.72), (cx, cy, floor_z + 0.86), mat=walnut_timber, bevel_w=0.003, col=col_arch)

    # --- 1C. Watertight Pitched Timber Raftered Roof + Recessed Rectangular Skylight Well ---
    sky_hw = 0.44
    sky_rear_y = 0.56
    sky_front_y = -0.22
    sky_cy = 0.5 * (sky_rear_y + sky_front_y)
    sky_len_y = sky_rear_y - sky_front_y
    roof_top_z = 1.30
    well_h = 0.15

    # Skylight recessed light-well timber curb
    for sy_name, sy in [("SkyCurb_Rear", sky_rear_y), ("SkyCurb_Front", sky_front_y)]:
        add_beveled_box(
            sy_name,
            (sky_hw * 2.0 + 0.09, 0.048, well_h),
            (0.0, sy, roof_top_z + well_h * 0.5 - 0.015),
            mat=walnut_timber,
            bevel_w=0.003,
            col=col_arch,
            uv_world_scale=1.1,
        )
    for sx_name, sx in [("SkyCurb_Left", -sky_hw), ("SkyCurb_Right", sky_hw)]:
        add_beveled_box(
            sx_name,
            (0.048, sky_len_y + 0.05, well_h),
            (sx, sky_cy, roof_top_z + well_h * 0.5 - 0.015),
            mat=walnut_timber,
            bevel_w=0.003,
            col=col_arch,
            uv_world_scale=1.1,
        )
    # Skylight clear glass pane
    add_beveled_box(
        "Skylight_Glass",
        (sky_hw * 2.0, sky_len_y, 0.004),
        (0.0, sky_cy, roof_top_z + well_h - 0.015),
        mat=glass,
        bevel_w=0.0,
        col=col_arch,
    )

    # Four watertight pitched roof faces built from exact shared 3D corners (ZERO seam gaps!)
    o_x = room_hw + 0.34
    o_ry = rear_y + 0.34
    o_fy = front_y - 0.34
    z_eave_out = eave_z - 0.09
    z_sky = roof_top_z + 0.01

    cRL = Vector((-o_x, o_ry, z_eave_out))
    cRR = Vector(( o_x, o_ry, z_eave_out))
    cFL = Vector((-o_x, o_fy, z_eave_out))
    cFR = Vector(( o_x, o_fy, z_eave_out))
    sRL = Vector((-sky_hw, sky_rear_y, z_sky))
    sRR = Vector(( sky_hw, sky_rear_y, z_sky))
    sFL = Vector((-sky_hw, sky_front_y, z_sky))
    sFR = Vector(( sky_hw, sky_front_y, z_sky))

    def build_roof_slope(name, p0, p1, p2, p3, n_rafters=9):
        # Solid thick plank decking slab lifted 2.8cm above rafters (casts authentic shadow under eaves!)
        e1 = p1 - p0
        e2 = p3 - p0
        fn = e1.cross(e2).normalized()
        if fn.z > 0:
            fn = -fn  # inward/downward normal
        up_vec = -fn
        bm = bmesh.new()
        uv_l = bm.loops.layers.uv.verify()
        bot_pts = [p0 + up_vec * 0.026, p1 + up_vec * 0.026, p2 + up_vec * 0.026, p3 + up_vec * 0.026]
        top_pts = [p + up_vec * 0.065 for p in bot_pts]
        bv = [bm.verts.new(p) for p in bot_pts]
        tv = [bm.verts.new(p) for p in top_pts]
        faces_def = [
            (bv[0], bv[1], bv[2], bv[3]),
            (tv[3], tv[2], tv[1], tv[0]),
            (bv[0], tv[0], tv[1], bv[1]),
            (bv[1], tv[1], tv[2], bv[2]),
            (bv[2], tv[2], tv[3], bv[3]),
            (bv[3], tv[3], tv[0], bv[0]),
        ]
        # Project UVs along slope eave axis & up-slope axis so planks run parallel to eaves!
        axis_u = (p1 - p0).normalized()
        axis_v = ((p3 + p2) * 0.5 - (p0 + p1) * 0.5).normalized()
        for fverts in faces_def:
            f = bm.faces.new(fverts)
            for lp in f.loops:
                rel = lp.vert.co - p0
                lp[uv_l].uv = (rel.dot(axis_u) * 0.85, rel.dot(axis_v) * 0.85)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        m = bpy.data.meshes.new(f"{name}_Deck")
        bm.to_mesh(m)
        bm.free()
        o = bpy.data.objects.new(f"{name}_Deck", m)
        o.data.materials.append(walnut_plank)
        col_arch.objects.link(o)

        # Exposed rhythmic rectangular beveled walnut rafters (垂木) aligned cleanly to slope plane!
        def add_oriented_beam(bname, a, b, width, depth):
            vec = b - a
            blen = vec.length
            if blen < 0.05:
                return
            mid = (a + b) * 0.5
            y_dir = vec.normalized()
            z_dir = (up_vec - y_dir * up_vec.dot(y_dir)).normalized()
            x_dir = y_dir.cross(z_dir).normalized()
            rot_m = Matrix((x_dir, y_dir, z_dir)).transposed().to_4x4()
            obj = add_beveled_box(bname, (width, blen, depth), mid, mat=walnut_timber, bevel_w=0.002, col=col_arch, uv_world_scale=1.1)
            obj.rotation_euler = rot_m.to_euler("XYZ")

        for r in range(1, n_rafters):
            t = r / float(n_rafters)
            a = p0.lerp(p1, t)
            b = p3.lerp(p2, t)
            add_oriented_beam(f"{name}_Rafter_{r}", a, b, 0.032, 0.056)

        # Mid-slope purlin beam
        m0 = p0.lerp(p3, 0.52) - up_vec * 0.012
        m1 = p1.lerp(p2, 0.52) - up_vec * 0.012
        add_oriented_beam(f"{name}_Purlin", m0, m1, 0.044, 0.046)

    build_roof_slope("Roof_Rear",  cRL, cRR, sRR, sRL, 9)
    build_roof_slope("Roof_Front", cFR, cFL, sFL, sFR, 9)
    build_roof_slope("Roof_Left",  cFL, cRL, sRL, sFL, 9)
    build_roof_slope("Roof_Right", cRR, cFR, sFR, sRR, 9)

    # Four solid walnut diagonal hip beams meeting cleanly at all 4 skylight corners
    for idx, (a, b) in enumerate([(cRL, sRL), (cRR, sRR), (cFL, sFL), (cFR, sFR)]):
        vec = b - a
        mid = (a + b) * 0.5
        y_dir = vec.normalized()
        z_dir = (Vector((0, 0, 1)) - y_dir * y_dir.z).normalized()
        x_dir = y_dir.cross(z_dir).normalized()
        rot_m = Matrix((x_dir, y_dir, z_dir)).transposed().to_4x4()
        hb = add_beveled_box(f"Roof_Hip_{idx}", (0.052, vec.length, 0.064), mid, mat=walnut_timber, bevel_w=0.0025, col=col_arch, uv_world_scale=1.0)
        hb.rotation_euler = rot_m.to_euler("XYZ")

    # --- 1D. Compact Solid-Walnut Workbench (4-Plank Beveled Top + Slatted Lower Shelf) ---
    desk_w, desk_d, desk_t = 0.96, 0.62, 0.034
    desk_cy = 0.12  # bottle sits at (0, 0, 0), slightly forward of table center just like Concept C!
    n_top_planks = 4
    pw_top = (desk_d - 0.0045) / n_top_planks
    for i in range(n_top_planks):
        py = (desk_cy - desk_d * 0.5) + (i + 0.5) * (desk_d / n_top_planks)
        add_beveled_box(
            f"Desk_TopPlank_{i}",
            (desk_w, pw_top, desk_t),
            (0.0, py, -desk_t * 0.5),
            mat=walnut_plank,
            bevel_w=0.0028,
            segs=2,
            col=col_furn,
            uv_world_scale=1.05,
        )

    # Apron rails & 4 sturdy tapered square walnut legs
    leg_xs = (-0.41, 0.41)
    leg_ys = (desk_cy - 0.23, desk_cy + 0.23)
    add_beveled_box("Desk_Apron_Front", (0.82, 0.024, 0.050), (0.0, leg_ys[0], -0.058), mat=walnut_timber, bevel_w=0.002, col=col_furn)
    add_beveled_box("Desk_Apron_Back",  (0.82, 0.024, 0.050), (0.0, leg_ys[1], -0.058), mat=walnut_timber, bevel_w=0.002, col=col_furn)
    for lx in leg_xs:
        add_beveled_box(f"Desk_Apron_Side_{lx:.2f}", (0.024, 0.46, 0.050), (lx, desk_cy, -0.058), mat=walnut_timber, bevel_w=0.002, col=col_furn)
        add_beveled_box(f"Desk_ShelfBearer_{lx:.2f}", (0.026, 0.48, 0.028), (lx, desk_cy, -0.468), mat=walnut_timber, bevel_w=0.002, col=col_furn)
        for ly in leg_ys:
            add_beveled_box(f"Desk_Leg_{lx:.2f}_{ly:.2f}", (0.044, 0.044, 0.65), (lx, ly, -0.355), mat=walnut_timber, bevel_w=0.003, col=col_furn)

    # 7 crisp walnut shelf slats on lower storage shelf (Z = -0.450m)
    shelf_z = -0.450
    for s in range(7):
        sy = (desk_cy - 0.205) + s * (0.410 / 6.0)
        add_beveled_box(f"Desk_ShelfSlat_{s}", (0.80, 0.048, 0.016), (0.0, sy, shelf_z - 0.008), mat=walnut_timber, bevel_w=0.002, col=col_furn)

    # Under-desk handmade thick-walled stoneware vessels (3 tactile Wabi-Sabi cups/pots)
    cup_prof = [
        (0.000, 0.000), (0.046, 0.000), (0.054, 0.014), (0.058, 0.068),
        (0.057, 0.114), (0.053, 0.118), (0.049, 0.114), (0.047, 0.012), (0.000, 0.012),
    ]
    add_lathe_vessel("Shelf_Stoneware_1", cup_prof, (-0.18, desk_cy - 0.06, shelf_z), stoneware_oat, col=col_furn, scale=(1.08, 1.08, 1.08))
    add_lathe_vessel("Shelf_Stoneware_2", cup_prof, (-0.05, desk_cy + 0.07, shelf_z), stoneware_umber, col=col_furn, scale=(0.98, 0.98, 0.94))
    add_lathe_vessel("Shelf_Stoneware_3", cup_prof, (-0.02, desk_cy - 0.10, shelf_z), stoneware_clay, col=col_furn, scale=(0.86, 0.86, 0.80))

    # Real photogrammetry wicker basket on lower shelf (warm light natural bamboo tone!)
    basket_gltf = os.path.join(cache_dir, "models/wicker_basket_01/wicker_basket_01_1k.gltf")
    if os.path.exists(basket_gltf):
        b_objs = import_gltf_prototypes(basket_gltf, col_furn, decimate_ratio=(0.20 if export_mode else 0.35), prefix="ShelfBasket")
        for bo in b_objs:
            bo.location = Vector((0.17, desk_cy + 0.02, shelf_z))
            bo.scale = Vector((0.60, 0.60, 0.98))
            bo.rotation_euler = Euler((0, 0, 0.45), "XYZ")
            # Warm/brighten raw dark wicker into sunlit natural bamboo weave!
            for mat in bo.data.materials:
                if mat and mat.use_nodes:
                    nt = mat.node_tree
                    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
                    if bsdf and bsdf.inputs["Base Color"].is_linked:
                        lnk = bsdf.inputs["Base Color"].links[0]
                        src = lnk.from_socket
                        nt.links.remove(lnk)
                        hsv = nt.nodes.new("ShaderNodeHueSaturation")
                        hsv.inputs["Saturation"].default_value = 1.15
                        hsv.inputs["Value"].default_value = 2.65
                        nt.links.new(src, hsv.inputs["Color"])
                        nt.links.new(hsv.outputs["Color"], bsdf.inputs["Base Color"])

    # --- 1E. Minimalist Desktop Companion: Matte Black Ceramic & Brushed-Brass Plant Mister ---
    m_pos = Vector((0.235, 0.08, 0.0))
    mister_body = [
        (0.000, 0.000), (0.026, 0.000), (0.034, 0.014), (0.035, 0.058),
        (0.024, 0.079), (0.014, 0.090), (0.014, 0.096), (0.000, 0.096),
    ]
    add_lathe_vessel("Desk_Mister_Body", mister_body, m_pos, black_ceramic, col=col_furn)
    mister_pump = [
        (0.000, 0.095), (0.0145, 0.095), (0.0145, 0.108), (0.010, 0.114),
        (0.0082, 0.125), (0.0070, 0.130), (0.000, 0.130),
    ]
    add_lathe_vessel("Desk_Mister_Pump", mister_pump, m_pos, brass, col=col_furn)
    add_tube_along_points(
        "Desk_Mister_Spout",
        [m_pos + Vector((0.006, 0.0, 0.116)), m_pos + Vector((0.032, -0.008, 0.121)), m_pos + Vector((0.044, -0.012, 0.123))],
        0.0024,
        brass,
        segs=10,
        col=col_furn,
    )
    # Brass finger ring loop
    ring_pts = []
    for k in range(17):
        a = 2.0 * math.pi * k / 16.0
        ring_pts.append(m_pos + Vector((-0.020 + 0.0105 * math.cos(a), 0.0, 0.108 + 0.0105 * math.sin(a))))
    add_tube_along_points("Desk_Mister_Ring", ring_pts, 0.0017, brass, segs=8, col=col_furn)

    # --- 1F. Curated Floor Greenery on Low Kyoto Walnut Plant Stands (花几) ---
    def build_walnut_stand(name, x, y, top_w, top_d, h, tall_stool=False):
        add_beveled_box(f"{name}_Top", (top_w, top_d, 0.018), (x, y, floor_z + h - 0.009), mat=walnut_timber, bevel_w=0.002, col=col_furn)
        lx, ly = top_w * 0.39, top_d * 0.39
        lw = 0.018 if tall_stool else 0.024
        for sx in (-1, 1):
            for sy in (-1, 1):
                add_beveled_box(
                    f"{name}_Leg_{sx}_{sy}",
                    (lw, lw, h - 0.012),
                    (x + sx * lx, y + sy * ly, floor_z + (h - 0.012) * 0.5),
                    mat=walnut_timber,
                    bevel_w=0.0015,
                    col=col_furn,
                )
        if tall_stool:
            add_beveled_box(f"{name}_RungX", (top_w * 0.78, 0.014, 0.014), (x, y, floor_z + h * 0.36), mat=walnut_timber, bevel_w=0.001, col=col_furn)
            add_beveled_box(f"{name}_RungY", (0.014, top_d * 0.78, 0.014), (x, y, floor_z + h * 0.36), mat=walnut_timber, bevel_w=0.001, col=col_furn)

    # Stand 1 (Rear-Right Left): Tall 4-legged walnut stool + handmade pot + lush real fern (clean breathing room!)
    s1_x, s1_y, s1_h = 0.68, 0.78, 0.145
    build_walnut_stand("FloorStand_Fern", s1_x, s1_y, 0.17, 0.17, s1_h, tall_stool=True)
    pot1_prof = [(0.0, 0.0), (0.058, 0.0), (0.070, 0.04), (0.076, 0.122), (0.070, 0.126), (0.065, 0.115), (0.0, 0.115)]
    add_lathe_vessel("Stand1_Pot", pot1_prof, (s1_x, s1_y, floor_z + s1_h), stoneware_clay, col=col_indoor_plants)

    # Stand 2 (Rear-Right Center): Low Kyoto walnut plinth + stoneware cylinder + tall graceful palm
    s2_x, s2_y, s2_h = 0.91, 0.76, 0.075
    build_walnut_stand("FloorStand_Palm", s2_x, s2_y, 0.19, 0.19, s2_h, tall_stool=False)
    pot2_prof = [(0.0, 0.0), (0.064, 0.0), (0.070, 0.155), (0.065, 0.160), (0.060, 0.148), (0.0, 0.148)]
    add_lathe_vessel("Stand2_Pot", pot2_prof, (s2_x, s2_y, floor_z + s2_h), stoneware_oat, col=col_indoor_plants)

    # Stand 3 (Rear-Right Corner): Low Kyoto walnut plinth + shallow dish + Moss Kokedama Bonsai!
    s3_x, s3_y, s3_h = 1.12, 0.62, 0.075
    build_walnut_stand("FloorStand_Bonsai", s3_x, s3_y, 0.21, 0.21, s3_h, tall_stool=False)
    dish_prof = [(0.0, 0.0), (0.060, 0.0), (0.095, 0.018), (0.102, 0.032), (0.096, 0.034), (0.088, 0.016), (0.0, 0.014)]
    add_lathe_vessel("Stand3_Saucer", dish_prof, (s3_x, s3_y, floor_z + s3_h), stoneware_oat, col=col_indoor_plants)

    # Moss kokedama ball (organic displaced mossy sphere)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=0.068, location=(s3_x, s3_y, floor_z + s3_h + 0.068))
    koke = bpy.context.active_object
    koke.name = "Stand3_Kokedama_Moss"
    koke.scale = Vector((1.06, 1.04, 0.88))
    koke.data.materials.append(mats["moss_velvet"])
    for p in koke.data.polygons:
        p.use_smooth = True
    for c in list(koke.users_collection):
        c.objects.unlink(koke)
    col_indoor_plants.objects.link(koke)

    # Gnarled Japanese maple bonsai trunk + branches + delicate real maple foliage pads
    b0 = Vector((s3_x, s3_y, floor_z + s3_h + 0.108))
    add_tube_along_points(
        "Stand3_Bonsai_Trunk",
        [b0, b0 + Vector((-0.022, 0.008, 0.085)), b0 + Vector((0.016, -0.006, 0.175)), b0 + Vector((-0.008, 0.004, 0.255))],
        [0.010, 0.0078, 0.0058, 0.0040],
        mats["cedar_bark"],
        segs=10,
        col=col_indoor_plants,
    )
    add_tube_along_points(
        "Stand3_Bonsai_Br1",
        [b0 + Vector((-0.014, 0.005, 0.125)), b0 + Vector((-0.072, 0.016, 0.165)), b0 + Vector((-0.115, 0.020, 0.188))],
        [0.0050, 0.0034, 0.0022],
        mats["cedar_bark"],
        segs=8,
        col=col_indoor_plants,
    )
    add_tube_along_points(
        "Stand3_Bonsai_Br2",
        [b0 + Vector((0.010, -0.004, 0.165)), b0 + Vector((0.070, -0.014, 0.210)), b0 + Vector((0.105, -0.010, 0.228))],
        [0.0048, 0.0032, 0.0020],
        mats["cedar_bark"],
        segs=8,
        col=col_indoor_plants,
    )
    for idx, pad_off in enumerate([Vector((-0.105, 0.018, 0.198)), Vector((0.098, -0.010, 0.234)), Vector((-0.006, 0.004, 0.266))]):
        for rot_k in range(2):
            bpy.ops.mesh.primitive_plane_add(size=0.118, location=b0 + pad_off + Vector((0, 0, rot_k * 0.012)))
            card = bpy.context.active_object
            card.name = f"Bonsai_Pad_{idx}_{rot_k}"
            card.rotation_euler = Euler((math.radians(32 + rot_k * 24), math.radians(rot_k * 16 - 8), rot_k * 1.55 + idx), "XYZ")
            card.data.materials.append(mats["maple_card"])
            for c in list(card.users_collection):
                c.objects.unlink(card)
            col_indoor_plants.objects.link(card)

    # Import real photogrammetry fern_02 (preserve sharp serrated pinnae at 0.72 ratio + rich damp woodland emerald!)
    fern_gltf = os.path.join(cache_dir, "models/fern_02/fern_02_1k.gltf")
    fern_protos = []
    if os.path.exists(fern_gltf):
        proto_col = get_collection("_Prototypes")
        fern_protos = import_gltf_prototypes(fern_gltf, proto_col, decimate_ratio=(0.72 if export_mode else 0.88), prefix="ProtoFern")
        for fp in fern_protos:
            for mat in fp.data.materials:
                if mat and mat.use_nodes and not mat.get("_eb_lifted"):
                    mat["_eb_lifted"] = True
                    nt = mat.node_tree
                    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
                    out_n = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
                    if bsdf and bsdf.inputs["Base Color"].is_linked:
                        lnk = bsdf.inputs["Base Color"].links[0]
                        src = lnk.from_socket
                        nt.links.remove(lnk)
                        hsv = nt.nodes.new("ShaderNodeHueSaturation")
                        hsv.inputs["Hue"].default_value = 0.510 if export_mode else 0.502
                        hsv.inputs["Saturation"].default_value = 1.18 if export_mode else 1.28
                        hsv.inputs["Value"].default_value = 1.06 if export_mode else 1.85
                        nt.links.new(src, hsv.inputs["Color"])
                        nt.links.new(hsv.outputs["Color"], bsdf.inputs["Base Color"])
                        if export_mode:
                            # Matte velvety botanical cuticle (eliminates waxy specular sheen!)
                            for rlk in list(bsdf.inputs["Roughness"].links):
                                nt.links.remove(rlk)
                            bsdf.inputs["Roughness"].default_value = 0.80
                        elif out_n and out_n.inputs["Surface"].is_linked:
                            transl = nt.nodes.new("ShaderNodeBsdfTranslucent")
                            nt.links.new(hsv.outputs["Color"], transl.inputs["Color"])
                            mix_sh = nt.nodes.new("ShaderNodeMixShader")
                            mix_sh.inputs["Fac"].default_value = 0.36
                            nt.links.new(bsdf.outputs["BSDF"], mix_sh.inputs[1])
                            nt.links.new(transl.outputs["BSDF"], mix_sh.inputs[2])
                            nt.links.new(mix_sh.outputs["Shader"], out_n.inputs["Surface"])
        if fern_protos:
            instance_mesh(fern_protos[0], "Stand1_Fern", (s1_x, s1_y, floor_z + s1_h + 0.110), (0, 0, 0.3), 0.62, col_indoor_plants)
            instance_mesh(fern_protos[1 if len(fern_protos) > 1 else 0], "Stand2_PalmFoliage", (s2_x, s2_y, floor_z + s2_h + 0.145), (0, 0, 1.4), (0.40, 0.40, 0.90), col_indoor_plants)

    # --- 1G. Preview-Only Stand-In Hero Terrarium Jar at (0, 0, 0) (Omitted during USDZ export!) ---
    if include_standin_bottle:
        col_hero = get_collection("StandIn_Terrarium")
        # Clear apothecary glass jar resting cleanly directly on the walnut table (just like Concept C!)
        jar_prof = [
            (0.000, 0.000), (0.092, 0.000), (0.100, 0.012), (0.100, 0.198),
            (0.090, 0.236), (0.068, 0.258), (0.068, 0.282), (0.074, 0.286),
            (0.066, 0.288), (0.064, 0.256), (0.095, 0.198), (0.095, 0.011), (0.000, 0.009),
        ]
        jar_glass = make_glass_material("StandIn_JarGlass", ior=1.50, roughness=0.012, reflect_strength=0.14)
        add_lathe_vessel("StandIn_Jar", jar_prof, (0, 0, 0), jar_glass, radial_segs=48, col=col_hero)
        # Crisp bright pebble drainage layer + charcoal seam + rich textured dark humus soil
        add_lathe_vessel("StandIn_Pebbles", [(0.0, 0.010), (0.093, 0.010), (0.093, 0.044), (0.0, 0.044)], (0, 0, 0), mats["jar_pebbles"], col=col_hero)
        add_lathe_vessel("StandIn_Soil", [(0.0, 0.044), (0.093, 0.044), (0.093, 0.096), (0.0, 0.096)], (0, 0, 0), mats["dark_soil"], col=col_hero)
        # Sculpted velvety moss cushions + dark driftwood + crisp mini woodland ferns inside jar!
        for mi, (mx, my, mz, msc) in enumerate([
            ( 0.032, -0.018, 0.096, (0.044, 0.038, 0.022)),
            (-0.028, -0.024, 0.095, (0.040, 0.035, 0.020)),
            ( 0.004,  0.028, 0.098, (0.048, 0.040, 0.025)),
            (-0.042,  0.015, 0.095, (0.032, 0.030, 0.018)),
        ]):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1.0, location=(mx, my, mz))
            mm = bpy.context.active_object
            mm.name = f"StandIn_Moss_{mi}"
            mm.scale = Vector(msc)
            for p in mm.data.polygons:
                p.use_smooth = True
            mm.data.materials.append(mats["moss_velvet"])
            for c in list(mm.users_collection):
                c.objects.unlink(mm)
            col_hero.objects.link(mm)
        if fern_protos:
            instance_mesh(fern_protos[0], "StandIn_JarPlant1", (-0.018,  0.016, 0.094), (0, 0, 0.7), 0.21, col_hero)
            instance_mesh(fern_protos[1 if len(fern_protos) > 1 else 0], "StandIn_JarPlant2", ( 0.026,  0.012, 0.094), (0, 0, 2.3), 0.18, col_hero)
            instance_mesh(fern_protos[0], "StandIn_JarPlant3", (-0.006, -0.026, 0.094), (0, 0, 4.1), 0.16, col_hero)
        add_tube_along_points(
            "StandIn_Driftwood_Main",
            [(-0.046, -0.016, 0.092), (-0.008, 0.006, 0.132), (0.028, 0.018, 0.168), (0.042, 0.022, 0.184)],
            [0.011, 0.008, 0.0055, 0.003],
            mats["walnut_dark"],
            col=col_hero,
        )
        add_tube_along_points(
            "StandIn_Driftwood_Fork",
            [(-0.008, 0.006, 0.132), (-0.026, 0.016, 0.162), (-0.036, 0.022, 0.176)],
            [0.0065, 0.0042, 0.0024],
            mats["walnut_dark"],
            col=col_hero,
        )

    return fern_protos


# ---------------------------------------------------------------------------
# 2. Build 100% True-3D Kyoto Mountain Valley, Creek, Mossy Boulders, Ferns & Forest!
# ---------------------------------------------------------------------------

def build_true_3d_exterior(cache_dir: str, mats: dict, cols: dict, fern_protos: list, export_mode: bool = False):
    col_ext = cols["exterior"]
    proto_col = get_collection("_Prototypes")
    rng = random.Random(777)

    # --- 2A. Continuous Sculpted 3D Mountain Valley & Carved Creek Bed Terrain (28m x 28m!) ---
    nx, ny = (54, 54) if export_mode else (76, 76)
    size_x, size_y = 28.0, 28.0
    bm = bmesh.new()
    uv_l = bm.loops.layers.uv.verify()
    col_l = bm.loops.layers.color.new("TerrainMask")  # R = pebble creek bed weight, G = mossy rock weight

    grid = []
    for iy in range(ny + 1):
        row = []
        y = -11.0 + (iy / ny) * size_y  # y in [-11, +17] (extends 16m past rear window!)
        for ix in range(nx + 1):
            x = -size_x * 0.5 + (ix / nx) * size_x
            z = terrain_height(x, y)
            row.append(bm.verts.new((x, y, z)))
        grid.append(row)

    for iy in range(ny):
        for ix in range(nx):
            v00 = grid[iy][ix]
            v10 = grid[iy][ix + 1]
            v11 = grid[iy + 1][ix + 1]
            v01 = grid[iy + 1][ix]
            f = bm.faces.new((v00, v10, v11, v01))
            for lp in f.loops:
                vx, vy, vz = lp.vert.co
                lp[uv_l].uv = (vx * 0.55, vy * 0.55)
                dc = abs(vx - creek_center_x(vy))
                hw = creek_half_width(vy)
                pebble_w = max(0.0, min(1.0, 1.0 - (dc - hw * 0.72) / (hw * 0.55)))
                moss_w = max(0.0, min(1.0, (vz + 0.72) * 1.1)) * (1.0 - pebble_w)
                lp[col_l] = (pebble_w, moss_w, 0.0, 1.0)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    t_mesh = bpy.data.meshes.new("Exterior_Valley_Terrain")
    bm.to_mesh(t_mesh)
    bm.free()
    for p in t_mesh.polygons:
        p.use_smooth = True
    t_obj = bpy.data.objects.new("Exterior_Valley_Terrain", t_mesh)
    t_obj.data.materials.append(mats["valley_terrain"])
    col_ext.objects.link(t_obj)

    # --- 2B. True-3D Contoured Mountain Stream Water Surface Mesh ---
    bm_w = bmesh.new()
    uv_w = bm_w.loops.layers.uv.verify()
    foam_l = bm_w.loops.layers.color.new("WaterFoam")  # R = whitewater rapid/edge foam factor
    w_rows = 52
    w_cols = 10
    w_grid = []
    for ir in range(w_rows + 1):
        y = -5.5 + (ir / w_rows) * 21.0  # y from -5.5 to +15.5
        cx = creek_center_x(y)
        hw = creek_half_width(y) * 1.18
        wz = water_surface_z(y)
        # Lively whitewater cascades over stepped rocky shelves (y ~ 2.7, 4.3, 6.0, 7.6, 9.6)
        rapid = (
            math.exp(-((y - 2.75) ** 2) * 1.6) * 0.92
            + math.exp(-((y - 4.35) ** 2) * 1.4) * 1.00
            + math.exp(-((y - 6.05) ** 2) * 1.4) * 0.95
            + math.exp(-((y - 7.65) ** 2) * 1.3) * 0.92
            + math.exp(-((y - 9.60) ** 2) * 1.2) * 0.85
            + 0.20
        )
        row = []
        for ic in range(w_cols + 1):
            u = (ic / w_cols) * 2.0 - 1.0
            x = cx + u * hw
            row.append((bm_w.verts.new((x, y, wz)), u, rapid))
        w_grid.append(row)

    for ir in range(w_rows):
        for ic in range(w_cols):
            a, ua, ra = w_grid[ir][ic]
            b, ub, rb = w_grid[ir][ic + 1]
            c, uc, rc = w_grid[ir + 1][ic + 1]
            d, ud, rd = w_grid[ir + 1][ic]
            f = bm_w.faces.new((a, b, c, d))
            for lp, u_val, r_val in zip(f.loops, [ua, ub, uc, ud], [ra, rb, rc, rd]):
                lp[uv_w].uv = ((u_val + 1.0) * 0.5, (lp.vert.co.y + 5.5) / 21.0)
                edge_f = max(0.0, abs(u_val) - 0.55) * 1.25
                lp[foam_l] = (min(1.0, r_val * (1.0 - 0.22 * abs(u_val)) + edge_f * 0.45), 0.0, 0.0, 1.0)

    bmesh.ops.recalc_face_normals(bm_w, faces=bm_w.faces)
    w_mesh = bpy.data.meshes.new("Exterior_Mountain_Creek_Water")
    bm_w.to_mesh(w_mesh)
    bm_w.free()
    for p in w_mesh.polygons:
        p.use_smooth = True
    w_obj = bpy.data.objects.new("Exterior_Mountain_Creek_Water", w_mesh)
    w_obj.data.materials.append(mats["creek_water"])
    col_ext.objects.link(w_obj)

    # --- 2C. Spatial Collision Resolver (Guarantees ZERO Boulder-on-Boulder, Fern-through-Rock, or Wall Clipping!) ---
    # Pavilion walls occupy X in [-1.28, +1.28], Y in [-1.42, +1.10], eaves extend +0.34m.
    placed_trees = []   # (x, y, trunk_r)
    placed_rocks = []   # (x, y, foot_r)
    placed_ferns = []   # (x, y, foot_r)
    placed_shrubs = []  # (x, y, foot_r)

    def inside_pavilion_pad(x: float, y: float, margin: float) -> bool:
        return (abs(x) < 1.34 + margin) and (-1.48 - margin < y < 1.16 + margin)

    def clear_of(lst, x: float, y: float, r: float, mult: float = 1.0, pad: float = 0.0) -> bool:
        for ox, oy, orad in lst:
            if math.hypot(x - ox, y - oy) < (r + orad) * mult + pad:
                return False
        return True

    # --- 2D. Real Photogrammetry 3D Cool Mossy Kyoto Granite Boulders (Chiseled Geometry + Natural Moss, ZERO Yellow Clay!) ---
    rock_protos_02 = []
    rock_protos_01 = []
    for rset, bucket in (("rock_moss_set_02", rock_protos_02), ("rock_moss_set_01", rock_protos_01)):
        rpath = os.path.join(cache_dir, f"models/{rset}/{rset}_1k.gltf")
        if os.path.exists(rpath):
            bucket.extend(import_gltf_prototypes(rpath, proto_col, decimate_ratio=(0.11 if export_mode else 0.16), prefix=f"Proto_{rset}"))

    # Grade BOTH rock sets into authentic cool wet Kyoto river granite + lush natural emerald moss!
    for rset_list, hue_sh, sat_m, val_m, tint_rgb in [
        (rock_protos_02, 0.525, 1.16, 0.86, (0.78, 0.96, 0.72)),
        (rock_protos_01, 0.560, 0.86, 0.70, (0.72, 0.90, 0.68)),
    ]:
        for rp in rset_list:
            for mat in rp.data.materials:
                if mat and mat.use_nodes and not mat.get("_eb_rock_graded"):
                    mat["_eb_rock_graded"] = True
                    nt = mat.node_tree
                    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
                    if bsdf and bsdf.inputs["Base Color"].is_linked:
                        lnk = bsdf.inputs["Base Color"].links[0]
                        src = lnk.from_socket
                        nt.links.remove(lnk)
                        hsv = nt.nodes.new("ShaderNodeHueSaturation")
                        hsv.inputs["Hue"].default_value = hue_sh
                        hsv.inputs["Saturation"].default_value = sat_m
                        hsv.inputs["Value"].default_value = val_m
                        nt.links.new(src, hsv.inputs["Color"])
                        mix_t = nt.nodes.new("ShaderNodeMix")
                        mix_t.data_type = "RGBA"
                        mix_t.blend_type = "MULTIPLY"
                        mix_t.inputs["Factor"].default_value = 1.0
                        mix_t.inputs["B"].default_value = (tint_rgb[0], tint_rgb[1], tint_rgb[2], 1.0)
                        nt.links.new(hsv.outputs["Color"], mix_t.inputs["A"])
                        nt.links.new(mix_t.outputs["Result"], bsdf.inputs["Base Color"])
                    if bsdf and export_mode:
                        # Velvety matte moss & rough damp granite (eliminates candle-wax highlights!)
                        for rlk in list(bsdf.inputs["Roughness"].links):
                            nt.links.remove(rlk)
                        bsdf.inputs["Roughness"].default_value = 0.90

    # Favor cool mossy granite rock_moss_set_02 (75%) with subtle accents from cool-graded rock_moss_set_01 (25%)
    rock_protos = rock_protos_02 * 3 + rock_protos_01
    # Measure exact physical XY footprint radius of each rock prototype for true collision-free placement!
    rock_base_radii = {}
    for rp in set(rock_protos):
        xs = [v.co.x for v in rp.data.vertices]
        ys = [v.co.y for v in rp.data.vertices]
        rock_base_radii[rp.data.name] = max(0.35, 0.5 * max(max(xs) - min(xs), max(ys) - min(ys))) if xs else 0.7

    # --- 2E. True 3D Multi-Branch Japanese Cedar (杉木), Woodland Maple & Real 3D Branching Understory Shrubs! ---
    def build_tree_archetype(name, is_cedar: bool, seed: int, branch_start_z: float = 1.25, trunk_r_scale: float = 1.0, is_shrub: bool = False):
        trng = random.Random(seed)
        bm_bark = bmesh.new()
        uv_b = bm_bark.loops.layers.uv.verify()
        bm_fol = bmesh.new()
        uv_f = bm_fol.loops.layers.uv.verify()

        def add_tapered_limb(pts, r_start, r_end, segs=8, uv_tile_v=4.0):
            rings = []
            prev_n = None
            n_p = len(pts)
            for i, p in enumerate(pts):
                t = i / max(1, n_p - 1)
                if i == 0:
                    tang = (pts[1] - p).normalized()
                elif i == n_p - 1:
                    tang = (p - pts[i - 1]).normalized()
                else:
                    tang = ((p - pts[i - 1]).normalized() + (pts[i + 1] - p).normalized()).normalized()
                if prev_n is None:
                    ref = Vector((1, 0, 0)) if abs(tang.x) < 0.85 else Vector((0, 1, 0))
                    n_ax = tang.cross(ref).normalized()
                else:
                    n_ax = (prev_n - tang * prev_n.dot(tang)).normalized()
                prev_n = n_ax
                b_ax = tang.cross(n_ax).normalized()
                rad = r_start * (1.0 - t) + r_end * t
                if i == 0:
                    rad *= 1.35
                ring = []
                for s in range(segs):
                    ang = 2.0 * math.pi * s / segs
                    flute = 1.0 + (0.12 * math.sin(ang * 4.0 + seed) if i == 0 else 0.03 * math.sin(ang * 3.0))
                    v = p + (n_ax * math.cos(ang) + b_ax * math.sin(ang)) * (rad * flute)
                    ring.append(bm_bark.verts.new(v))
                rings.append(ring)
            for i in range(n_p - 1):
                v0 = (i / max(1, n_p - 1)) * uv_tile_v
                v1 = ((i + 1) / max(1, n_p - 1)) * uv_tile_v
                for s in range(segs):
                    sn = (s + 1) % segs
                    f = bm_bark.faces.new((rings[i][s], rings[i][sn], rings[i + 1][sn], rings[i + 1][s]))
                    for lp, uv in zip(f.loops, [(s / segs * 2.0, v0), ((s + 1) / segs * 2.0, v0), ((s + 1) / segs * 2.0, v1), (s / segs * 2.0, v1)]):
                        lp[uv_b].uv = uv

        def add_curved_foliage_card(origin, dir_vec, width, length, droop=0.18, roll=0.0):
            """Arched 2x2 3D botanical foliage bough spray using cropped trunk-free alpha cards."""
            fwd = dir_vec.normalized()
            side = fwd.cross(Vector((0, 0, 1)))
            if side.length < 1e-4:
                side = Vector((1, 0, 0))
            side.normalize()
            up = side.cross(fwd).normalized()
            cr, sr = math.cos(roll), math.sin(roll)
            s2 = side * cr + up * sr
            u2 = -side * sr + up * cr

            pts2d = []
            for iv in range(3):
                v = iv / 2.0
                row = []
                for iu in range(3):
                    u = iu / 2.0
                    dx = (u - 0.5) * width
                    dz = math.sin(v * math.pi) * (length * 0.14) - (v * v) * droop * length - abs(u - 0.5) * 0.10 * width
                    pt = origin + fwd * (v * length) + s2 * dx + u2 * dz
                    row.append(bm_fol.verts.new(pt))
                pts2d.append(row)
            for iv in range(2):
                for iu in range(2):
                    f = bm_fol.faces.new((pts2d[iv][iu], pts2d[iv][iu + 1], pts2d[iv + 1][iu + 1], pts2d[iv + 1][iu]))
                    uvs = [(iu / 2.0, iv / 2.0), ((iu + 1) / 2.0, iv / 2.0), ((iu + 1) / 2.0, (iv + 1) / 2.0), (iu / 2.0, (iv + 1) / 2.0)]
                    for lp, uv in zip(f.loops, uvs):
                        lp[uv_f].uv = uv

        if is_shrub:
            # Lush True 3D Multi-Stem Branching Kyoto Understory Shrub (6 arching stems + full layered leafy canopy!)
            n_stems = 6
            for si in range(n_stems):
                az = si * (2.0 * math.pi / n_stems) + trng.uniform(-0.28, 0.28)
                elev = trng.uniform(0.32, 0.78)
                slen = trng.uniform(1.05, 1.55)
                d_vec = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev))).normalized()
                p0 = Vector((0.0, 0.0, -0.45))
                p1 = Vector((math.cos(az) * 0.06, math.sin(az) * 0.06, 0.10))
                p2 = p1 + d_vec * (slen * 0.55)
                p3 = p1 + d_vec * slen + Vector((0, 0, -0.06))
                add_tapered_limb([p0, p1, p2, p3], 0.020, 0.006, segs=5, uv_tile_v=2.0)
                # Full outward-arching leafy bough sprays (ZERO flat vertical X-planes!)
                spray_dir = Vector((math.cos(az), math.sin(az), trng.uniform(0.02, 0.24))).normalized()
                add_curved_foliage_card(p1.lerp(p2, 0.55), spray_dir, 1.15, 1.20, droop=0.20, roll=trng.uniform(-0.26, 0.26))
                add_curved_foliage_card(p2, spray_dir, 1.05, 1.10, droop=0.24, roll=trng.uniform(-0.30, 0.30))
                az2 = az + trng.choice([-0.52, 0.52])
                s_dir2 = Vector((math.cos(az2), math.sin(az2), trng.uniform(0.08, 0.32))).normalized()
                add_curved_foliage_card(p2.lerp(p3, 0.50), s_dir2, 0.92, 0.96, droop=0.22, roll=trng.uniform(-0.25, 0.25))
        elif is_cedar:
            # Towering Kyoto Japanese Cedar (Cryptomeria japonica): deeply anchored straight trunk + dense layered boughs
            h = trng.uniform(7.8, 9.6)
            r0 = trng.uniform(0.115, 0.16) * trunk_r_scale
            trunk_pts = [
                Vector((0.0, 0.0, -0.95)),
                Vector((0.0, 0.0,  0.00)),
                Vector((trng.uniform(-0.04, 0.04), trng.uniform(-0.04, 0.04), h * 0.25)),
                Vector((trng.uniform(-0.07, 0.07), trng.uniform(-0.07, 0.07), h * 0.55)),
                Vector((trng.uniform(-0.09, 0.09), trng.uniform(-0.09, 0.09), h * 0.82)),
                Vector((trng.uniform(-0.10, 0.10), trng.uniform(-0.10, 0.10), h)),
            ]
            add_tapered_limb(trunk_pts, r0, r0 * 0.18, segs=10, uv_tile_v=10.0)

            n_tiers = 14
            for ti in range(n_tiers):
                frac = ti / float(n_tiers - 1)
                bz = branch_start_z + frac * (h - branch_start_z - 0.35)
                cx = trunk_pts[3].x * frac
                cy = trunk_pts[3].y * frac
                n_br = 4 if frac < 0.78 else 3
                span_scale = (1.28 - 0.58 * frac) * trng.uniform(0.90, 1.14)
                for bi in range(n_br):
                    az = (ti * 2.39996) + (bi * (2.0 * math.pi / n_br)) + trng.uniform(-0.22, 0.22)
                    b_len = 1.60 * span_scale
                    d_xy = Vector((math.cos(az), math.sin(az), 0.0))
                    p_root = Vector((cx, cy, bz))
                    p_mid = p_root + d_xy * (b_len * 0.55) + Vector((0, 0, -0.10 * b_len))
                    p_tip = p_root + d_xy * b_len + Vector((0, 0, 0.02 * b_len))
                    add_tapered_limb([p_root, p_mid, p_tip], 0.022 * span_scale, 0.008, segs=5, uv_tile_v=2.0)

                    b_dir = (p_tip - p_root).normalized()
                    add_curved_foliage_card(p_root + b_dir * 0.12, b_dir, b_len * 1.10, b_len * 1.24, droop=0.16, roll=0.12)
                    add_curved_foliage_card(p_root + b_dir * 0.20, b_dir, b_len * 0.92, b_len * 1.06, droop=0.22, roll=0.82)
        else:
            # Graceful Lush Kyoto Woodland Broadleaf / Mountain Maple (rich mid-window layered green crown!)
            h = trng.uniform(4.4, 5.8)
            r0 = trng.uniform(0.08, 0.115)
            lean = Vector((trng.uniform(-0.20, 0.20), trng.uniform(-0.20, 0.20), 0.0))
            fork_p = Vector((lean.x * 0.45, lean.y * 0.45, h * 0.24))
            add_tapered_limb([Vector((0, 0, -0.95)), Vector((0, 0, 0.0)), fork_p * 0.52, fork_p], r0, r0 * 0.58, segs=9, uv_tile_v=5.5)

            n_limbs = 6
            for li in range(n_limbs):
                az = li * (2.0 * math.pi / n_limbs) + trng.uniform(-0.30, 0.30)
                elev = trng.uniform(0.24, 0.72)
                l_len = trng.uniform(1.85, 2.55)
                l_dir = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev))).normalized()
                l_mid = fork_p + l_dir * (l_len * 0.52) + Vector((0, 0, 0.14))
                l_tip = fork_p + l_dir * l_len
                add_tapered_limb([fork_p, l_mid, l_tip], r0 * 0.42, 0.013, segs=6, uv_tile_v=3.0)

                for sb in range(3):
                    saz = az + (sb - 1) * 0.55 + trng.uniform(-0.18, 0.18)
                    s_orig = l_mid.lerp(l_tip, 0.22 + sb * 0.34)
                    s_dir = Vector((math.cos(saz), math.sin(saz), trng.uniform(-0.14, 0.28))).normalized()
                    c_w = trng.uniform(1.50, 2.00)
                    c_l = trng.uniform(1.50, 2.00)
                    add_curved_foliage_card(s_orig - s_dir * 0.12, s_dir, c_w, c_l, droop=0.22, roll=trng.uniform(-0.32, 0.32))
                    if sb == 1:
                        add_curved_foliage_card(s_orig - s_dir * 0.08, s_dir, c_w * 0.88, c_l * 0.92, droop=0.18, roll=0.72)

        bmesh.ops.recalc_face_normals(bm_bark, faces=bm_bark.faces)
        bmesh.ops.recalc_face_normals(bm_fol, faces=bm_fol.faces)

        m_bark = bpy.data.meshes.new(f"{name}_BarkMesh")
        bm_bark.to_mesh(m_bark)
        bm_bark.free()
        for p in m_bark.polygons:
            p.use_smooth = True
        m_bark.materials.append(mats["cedar_bark"])

        m_fol = bpy.data.meshes.new(f"{name}_FolMesh")
        bm_fol.to_mesh(m_fol)
        bm_fol.free()
        for p in m_fol.polygons:
            p.use_smooth = True
        m_fol.materials.append(mats["cedar_card"] if is_cedar else mats["maple_card"])

        ob_b = bpy.data.objects.new(f"{name}_BarkProto", m_bark)
        ob_f = bpy.data.objects.new(f"{name}_FolProto", m_fol)
        proto_col.objects.link(ob_b)
        proto_col.objects.link(ob_f)
        return (ob_b, ob_f)

    cedar_protos = [build_tree_archetype(f"CedarProto_{i}", True, 100 + i * 17, branch_start_z=1.22) for i in range(2)]
    hero_cedar_protos = [build_tree_archetype("HeroCedarProto_0", True, 142, branch_start_z=2.55, trunk_r_scale=1.22)]
    maple_protos = [build_tree_archetype(f"MapleProto_{i}", False, 200 + i * 23) for i in range(2)]
    shrub_protos = [build_tree_archetype(f"UnderstoryShrub_{i}", False, 300 + i * 31, is_shrub=True) for i in range(2)]

    def try_place_tree(protos, idx, name, x, y, scale=1.0, yaw=0.0, min_sep=1.50, wall_margin=0.95):
        if inside_pavilion_pad(x, y, wall_margin):
            return False
        if not clear_of(placed_trees, x, y, min_sep * 0.5, mult=1.0):
            return False
        ob_b, ob_f = protos[idx % len(protos)]
        z = terrain_height(x, y)
        instance_mesh(ob_b, f"{name}_Bark", (x, y, z), (0, 0, yaw), scale, col_ext)
        instance_mesh(ob_f, f"{name}_Fol",  (x, y, z), (0, 0, yaw), scale, col_ext)
        placed_trees.append((x, y, 0.24 * scale))
        return True

    # 1) Place Trees FIRST so all boulders, ferns & shrubs nestle cleanly around trunks with ZERO overlap!
    try_place_tree(hero_cedar_protos, 0, "HeroCedar_Left1",     -2.38,  0.88, scale=1.08, yaw=0.3, min_sep=1.2, wall_margin=0.75)
    try_place_tree(hero_cedar_protos, 0, "HeroCedar_RearLeft",  -1.62,  2.85, scale=1.02, yaw=2.4, min_sep=1.2, wall_margin=0.75)
    try_place_tree(cedar_protos,      1, "HeroCedar_Left2",     -3.55,  2.95, scale=1.16, yaw=1.7)
    try_place_tree(maple_protos,      0, "HeroMaple_LeftSlope", -3.45, -0.55, scale=0.94, yaw=0.9)
    try_place_tree(maple_protos,      1, "HeroMaple_RightCreek", 3.25,  3.25, scale=1.08, yaw=-1.8)
    try_place_tree(cedar_protos,      1, "HeroCedar_Right1",     3.65,  1.65, scale=1.08, yaw=0.6)
    try_place_tree(maple_protos,      0, "HeroMaple_RightBank",  3.85, -0.65, scale=0.98, yaw=-2.6)
    try_place_tree(cedar_protos,      0, "HeroCedar_RearRight",  3.05,  5.25, scale=1.14, yaw=1.2)
    try_place_tree(maple_protos,      1, "HeroMaple_MidLeft",   -2.55,  5.35, scale=1.06, yaw=0.5)

    ring_specs = [
        (-4.1,  4.6, True,  1.15), (-5.0,  7.0, True,  1.25), (-2.3,  7.2, False, 1.15),
        (-3.8,  9.2, True,  1.28), (-1.8, 10.4, False, 1.18), (-4.4, 11.6, True,  1.35),
        (-2.2, 12.8, True,  1.38), (-0.5, 14.0, False, 1.32), ( 1.0, 14.8, True,  1.42),
        ( 2.3, 12.9, False, 1.30), (-1.5, 15.4, True,  1.48), ( 2.0, 15.8, True,  1.48),
        ( 3.5, 12.6, True,  1.34),
        ( 2.5,  8.8, False, 1.16), ( 3.9,  7.4, True,  1.24), ( 5.0,  9.9, True,  1.30),
        ( 5.0,  4.8, True,  1.20), ( 5.5,  2.3, False, 1.10), ( 5.8, -0.9, True,  1.18),
        ( 4.5,  3.5, False, 1.16), ( 5.4,  0.8, True,  1.22),
        ( 4.8, -3.2, False, 1.05), ( 3.4, -4.6, True,  1.12), ( 1.4, -4.5, False, 1.00),
        (-0.8, -4.7, True,  1.10), (-3.1, -3.9, False, 1.05), (-4.5, -2.7, True,  1.15),
        (-4.9,  0.2, True,  1.22), (-5.6,  2.8, False, 1.15), (-6.2,  5.6, True,  1.28),
        (-7.2,  8.8, True,  1.40), (-5.4, 13.5, True,  1.42),
        ( 4.6, 13.9, True,  1.42), ( 6.9, 10.6, True,  1.35), ( 7.5,  5.8, True,  1.30),
        ( 7.3,  0.5, True,  1.25), ( 5.9, -5.8, True,  1.20), (-5.6, -5.2, True,  1.22),
        (-7.1, -1.2, True,  1.28),
    ]
    for i, (tx, ty, is_c, tsc) in enumerate(ring_specs):
        try_place_tree(
            cedar_protos if is_c else maple_protos,
            i,
            f"ForestTree_{i}",
            tx + rng.uniform(-0.25, 0.25),
            ty + rng.uniform(-0.25, 0.25),
            scale=tsc * rng.uniform(0.92, 1.08),
            yaw=rng.uniform(0, 6.28),
        )

    # 2) Place Mossy River Boulders & Creek Stones SECOND with strict Rock-Rock & Rock-Tree clearance!
    def try_place_rock(proto, name, bx, by, sc, yaw, sy_ratio=1.0, sz_ratio=0.85, is_stream=False):
        foot_r = rock_base_radii.get(proto.data.name, 0.7) * sc * max(1.0, sy_ratio)
        if inside_pavilion_pad(bx, by, foot_r + 0.16):
            return False
        if not clear_of(placed_trees, bx, by, foot_r, mult=1.0, pad=0.18):
            return False
        if not clear_of(placed_rocks, bx, by, foot_r, mult=0.92, pad=0.04):
            return False
        if is_stream:
            bz = water_surface_z(by) - 0.16 * sc
        else:
            bz = terrain_height(bx, by) - 0.08 * sc
        instance_mesh(
            proto,
            name,
            (bx, by, bz),
            (rng.uniform(-0.07, 0.07), rng.uniform(-0.07, 0.07), yaw),
            (sc, sc * sy_ratio, sc * sz_ratio),
            col_ext,
        )
        placed_rocks.append((bx, by, foot_r))
        return True

    if rock_protos:
        hero_boulders = [
            # Left mossy forest embankment
            (-2.02,  0.52, 0.36, 0.4), (-2.85,  1.62, 0.44, 1.3),
            (-2.05, -0.58, 0.28, 2.2), (-2.95, -0.18, 0.38, 0.8),
            (-3.60,  2.35, 0.48, 1.9),
            # Emerging creek-bed & stream-bank boulders breaking the stream into natural pools!
            ( 0.62,  2.85, 0.34, 0.6), (-0.28,  3.65, 0.32, 1.7),
            ( 1.35,  2.42, 0.30, 2.5), ( 0.92,  4.45, 0.36, 0.9),
            ( 0.10,  4.85, 0.28, 1.4), (-0.65,  2.22, 0.28, 1.1),
            ( 1.78,  1.65, 0.28, 2.0), ( 0.35,  5.75, 0.36, 0.3),
            ( 1.32,  6.25, 0.40, 1.4), (-0.52,  6.05, 0.32, 2.2),
            (-1.05,  5.05, 0.36, 2.7), ( 0.72,  7.55, 0.40, 0.8),
            (-0.18,  8.15, 0.34, 1.9), ( 1.35,  9.05, 0.42, 0.5),
            ( 0.32,  9.85, 0.38, 2.6),
            # Right-window stream bank boulders
            ( 2.18,  0.48, 0.28, 1.2), ( 3.10,  0.98, 0.38, 2.4),
            ( 2.65, -0.88, 0.30, 0.7), ( 3.55, -0.05, 0.40, 1.6),
            # Front-window (-Y) boulders for lush 360° orbits
            (-1.25, -2.40, 0.34, 1.1), ( 0.88, -2.55, 0.32, 2.3),
            (-2.55, -2.95, 0.40, 0.5), (-0.55, -3.85, 0.38, 1.8),
            ( 1.55, -3.65, 0.36, 2.9), (-3.85, -2.45, 0.42, 0.9),
            ( 2.85, -3.25, 0.40, 1.4), (-1.85, -4.45, 0.42, 2.1),
            ( 0.25, -4.65, 0.38, 0.7), ( 3.45, -4.15, 0.42, 1.9),
        ]
        for idx, (bx, by, sc, yaw) in enumerate(hero_boulders):
            proto = rock_protos[idx % len(rock_protos)]
            dc = abs(bx - creek_center_x(by))
            in_stream = (dc < creek_half_width(by) * 1.15 and by > 1.8)
            try_place_rock(proto, f"MossBoulder_Hero_{idx}", bx, by, sc, yaw,
                           sy_ratio=rng.uniform(0.88, 1.12), sz_ratio=rng.uniform(0.76, 1.00), is_stream=in_stream)

        # Collision-checked river cobbles & bank stones (ZERO boulder-on-boulder stacking!)
        placed_extra = 0
        for attempt in range(260):
            if placed_extra >= 62:
                break
            sy = rng.uniform(-0.8, 12.0)
            if placed_extra < 44:
                side = rng.uniform(-0.95, 0.95) if attempt % 3 != 0 else rng.choice([-1.0, 1.0]) * rng.uniform(0.82, 1.30)
                sx = creek_center_x(sy) + side * creek_half_width(sy)
                sc = rng.uniform(0.16, 0.30)
                in_s = True
            else:
                sx = rng.uniform(-4.8, 4.6)
                sc = rng.uniform(0.22, 0.42)
                in_s = False
            proto = rock_protos[(attempt * 5 + 3) % len(rock_protos)]
            if try_place_rock(proto, f"CreekStone_{placed_extra}", sx, sy, sc, rng.uniform(0, 6.28),
                              sy_ratio=rng.uniform(0.85, 1.12), sz_ratio=rng.uniform(0.54, 0.84), is_stream=in_s):
                placed_extra += 1

    # 3) Place Real 3D Branching Understory Shrubs via spiral collision search (ZERO flat X-planes, ZERO rock/trunk overlap!)
    spiral_offsets = [(0.0, 0.0)]
    for ring_r in (0.45, 0.85, 1.25):
        for k in range(8):
            ang = k * (math.pi * 0.25)
            spiral_offsets.append((math.cos(ang) * ring_r, math.sin(ang) * ring_r))

    shrub_candidates = [
        # Left & rear-left lush mossy woodland hillside (fills mid-window height cleanly behind boulders!)
        (-2.55,  1.85, 1.12), (-3.10,  0.35, 1.15), (-2.30,  3.35, 1.20),
        (-1.45,  3.65, 1.15), (-1.95,  4.65, 1.22), (-3.75,  3.65, 1.28),
        (-2.95,  5.85, 1.32), (-0.95,  5.85, 1.20), (-3.55,  1.85, 1.20),
        (-4.25,  0.45, 1.25), (-2.25,  7.60, 1.35), (-0.75,  7.75, 1.35),
        # Right & rear-right stream bank lush shrubs
        ( 2.65,  2.15, 1.15), ( 3.35,  1.15, 1.18), ( 3.75,  2.85, 1.24),
        ( 4.15,  0.35, 1.22), ( 3.05,  4.55, 1.28), ( 2.55,  6.35, 1.32),
        ( 4.65,  3.95, 1.32), ( 3.55, -1.25, 1.15), (-3.35, -1.35, 1.15),
        ( 1.95,  8.35, 1.35), ( 4.65,  1.75, 1.28), ( 5.15,  2.95, 1.35),
        ( 4.85,  0.15, 1.25), ( 4.25,  5.55, 1.32),
        # Front-window (-Y) lush 3D understory saplings grounding rear tree roots cleanly!
        (-2.25, -3.25, 1.18), (-0.75, -3.55, 1.22), ( 1.15, -3.45, 1.18),
        ( 2.85, -3.55, 1.22), (-3.85, -2.75, 1.25), (-1.85, -4.85, 1.32),
        ( 0.25, -5.05, 1.32), ( 2.25, -4.85, 1.28), (-4.55, -4.15, 1.35),
        ( 4.05, -4.35, 1.30),
    ]
    sh_idx = 0
    for sx, sy, ssc in shrub_candidates:
        for ox, oy in spiral_offsets:
            cx, cy = sx + ox, sy + oy
            if inside_pavilion_pad(cx, cy, 0.85):
                continue
            if abs(cx - creek_center_x(cy)) < creek_half_width(cy) * 1.02 and cy > 1.5:
                continue
            if not clear_of(placed_trees, cx, cy, 0.32, mult=1.0, pad=0.14):
                continue
            if not clear_of(placed_rocks, cx, cy, 0.26, mult=1.0, pad=0.12):
                continue
            if not clear_of(placed_shrubs, cx, cy, 0.52, mult=1.0):
                continue
            ob_b, ob_f = shrub_protos[sh_idx % len(shrub_protos)]
            sz = terrain_height(cx, cy)
            yaw = rng.uniform(0, 6.28)
            instance_mesh(ob_b, f"UnderstoryShrub_{sh_idx}_Bark", (cx, cy, sz), (0, 0, yaw), ssc, col_ext)
            instance_mesh(ob_f, f"UnderstoryShrub_{sh_idx}_Fol",  (cx, cy, sz), (0, 0, yaw), ssc, col_ext)
            placed_shrubs.append((cx, cy, 0.45 * ssc))
            sh_idx += 1
            break

    # 4) Place Real Photogrammetry 3D Woodland Ferns LAST via spiral collision search (ZERO rock/wall stabbing!)
    if fern_protos:
        fern_spots = [
            # Left mossy embankment (strictly >= 0.46m outside left glass!)
            (-1.90,  0.02, 1.18), (-2.05,  1.15, 1.26), (-1.92, -0.95, 1.18),
            (-2.45,  0.32, 1.32), (-2.55,  1.32, 1.36), (-2.42, -0.35, 1.28),
            (-2.95,  0.88, 1.42), (-3.10,  2.05, 1.46), (-2.25,  1.95, 1.32),
            (-3.55,  0.15, 1.48), (-3.65,  1.45, 1.52), (-3.40,  2.95, 1.52),
            # Rear creek-bank lush fern fringe (clear of pavilion & creek boulders!)
            (-1.42,  1.78, 1.22), (-0.88,  1.88, 1.18), (-0.28,  1.98, 1.14),
            ( 1.65,  1.88, 1.20), ( 2.08,  2.22, 1.26), (-1.75,  2.65, 1.36),
            (-1.05,  3.05, 1.36), (-1.45,  3.75, 1.42), (-0.75,  3.95, 1.38),
            ( 2.05,  3.35, 1.40), (-1.30,  4.35, 1.48), ( 2.45,  4.15, 1.48),
            (-0.95,  5.55, 1.52), ( 2.35,  5.65, 1.52), (-2.15,  4.55, 1.50),
            # Right glass stream-bank & hillside understory
            ( 1.98,  1.05, 1.18), ( 2.95,  0.35, 1.36), ( 3.15, -0.55, 1.36),
            ( 2.85,  1.65, 1.42), ( 3.35,  2.45, 1.48), ( 3.75,  0.85, 1.52),
            ( 4.10,  1.95, 1.56), ( 4.25,  3.25, 1.58), ( 3.85, -0.45, 1.48),
            ( 4.55,  0.65, 1.62), ( 4.85,  2.55, 1.65), ( 3.60,  4.85, 1.56),
            # Behind viewer (-Y <= -1.95m) — lush 360° groundcover around rear boulders & trunks!
            (-1.15, -2.05, 1.24), ( 0.78, -2.15, 1.24), (-0.15, -2.25, 1.20),
            ( 1.88, -2.05, 1.28), (-2.18, -1.85, 1.32), (-2.85, -2.55, 1.48),
            (-1.65, -3.15, 1.48), (-0.55, -3.35, 1.48), ( 0.65, -3.25, 1.48),
            ( 1.95, -3.15, 1.48), ( 2.85, -2.75, 1.48), (-3.45, -3.55, 1.56),
            (-2.15, -4.15, 1.56), (-0.75, -4.25, 1.56), ( 0.95, -4.05, 1.56),
            ( 2.45, -3.95, 1.56), (-4.15, -2.55, 1.56), ( 3.65, -3.55, 1.60),
            # Midground slopes
            (-2.45,  2.95, 1.52), (-1.95,  3.75, 1.52), (-2.95,  4.20, 1.60),
            (-1.50,  4.95, 1.56), (-2.60,  5.65, 1.65), (-3.60,  5.25, 1.65),
            (-1.90,  6.55, 1.65), (-0.98,  6.90, 1.60), (-2.90,  7.45, 1.70),
            ( 2.50,  5.15, 1.56), ( 3.20,  6.00, 1.65), ( 2.20,  6.90, 1.65),
            ( 3.30,  7.45, 1.70), ( 1.90,  7.95, 1.65), (-0.48,  7.90, 1.60),
            (-3.98,  3.50, 1.65), (-4.28,  1.88, 1.60), ( 4.38,  4.30, 1.65),
        ]
        f_idx = 0
        for fx, fy, fsc in fern_spots:
            f_rad = 0.25 * fsc
            for off_x, off_y in spiral_offsets:
                cx, cy = fx + off_x, fy + off_y
                if inside_pavilion_pad(cx, cy, f_rad + 0.14):
                    continue
                if abs(cx - creek_center_x(cy)) < creek_half_width(cy) * 0.90 and cy > 1.5:
                    continue
                if not clear_of(placed_rocks, cx, cy, f_rad, mult=0.80, pad=0.10):
                    continue
                if not clear_of(placed_trees, cx, cy, f_rad, mult=0.72, pad=0.12):
                    continue
                if not clear_of(placed_ferns, cx, cy, f_rad, mult=0.62):
                    continue
                proto = fern_protos[f_idx % len(fern_protos)]
                fz = terrain_height(cx, cy) - 0.03
                instance_mesh(
                    proto,
                    f"ExtFern_{f_idx}",
                    (cx, cy, fz),
                    (rng.uniform(-0.10, 0.10), rng.uniform(-0.10, 0.10), rng.uniform(0, 6.28)),
                    fsc * rng.uniform(0.92, 1.12),
                    col_ext,
                )
                placed_ferns.append((cx, cy, f_rad))
                f_idx += 1
                break
        print(f"[Exterior] Collision-free placed: {len(placed_trees)} trees, {len(placed_rocks)} boulders/stones, {len(placed_shrubs)} 3D shrubs, {len(placed_ferns)} ferns")

    # Hide prototype collection from viewport & render so only instanced world meshes appear!
    proto_col.hide_render = True
    proto_col.hide_viewport = True


# ---------------------------------------------------------------------------
# 3. Materials Library (100% Real CC0 2K PBR + Custom Procedural Water & Terrain Blend)
# ---------------------------------------------------------------------------

def build_materials(cache_dir: str, export_mode: bool = False):
    mats = {}

    # Unified hand-rubbed MATTE oiled Kyoto walnut/cedar (roughness 0.64..0.82 kills ALL candle-wax glare in SceneKit!)
    mats["walnut_plank"] = make_pbr_material(
        "Mat_Walnut_Plank", cache_dir, "oak_wood_planks",
        uv_scale=(1.0, 1.0), tint=(0.62, 0.39, 0.20), sat=1.06, val=0.36,
        rough_mult=0.55, rough_add=0.46, normal_strength=1.15, specular=0.22, ao_strength=0.92,
    )
    mats["walnut_timber"] = make_pbr_material(
        "Mat_Walnut_Timber", cache_dir, "oak_wood_planks",
        uv_scale=(0.85, 0.85), tint=(0.54, 0.34, 0.17), sat=1.08, val=0.32,
        rough_mult=0.55, rough_add=0.48, normal_strength=0.95, specular=0.22, ao_strength=0.88,
    )
    mats["walnut_dark"] = make_pbr_material(
        "Mat_Walnut_Dark", cache_dir, "american_walnut_veneer",
        uv_scale=(1.0, 1.0), tint=(0.34, 0.21, 0.11), sat=1.10, val=0.44,
        rough_mult=0.60, rough_add=0.46, normal_strength=0.75, specular=0.20,
    )
    # Ultra-matte hand-troweled sand-beige diatomaceous plaster (珪藻土: zero glare, rich tactile clay texture!)
    mats["plaster"] = make_pbr_material(
        "Mat_Diatom_Plaster", cache_dir, "clay_plaster",
        uv_scale=(1.2, 1.2), tint=(0.98, 0.94, 0.85), sat=0.72, val=1.62,
        rough_mult=0.35, rough_add=0.72, normal_strength=1.10, specular=0.10, ao_strength=0.68,
    )
    # Honed tactile matte Kyoto slate flagstones
    mats["slate"] = make_pbr_material(
        "Mat_Kyoto_Slate", cache_dir, "concrete_floor_02",
        uv_scale=(1.0, 1.0), tint=(0.70, 0.75, 0.77), sat=0.30, val=0.88,
        rough_mult=0.55, rough_add=0.44, normal_strength=1.05, specular=0.22, ao_strength=0.80,
    )
    # Recessed matte mortar bed under slate tiles
    m_mort = bpy.data.materials.new("Mat_Slate_Mortar")
    m_mort.use_nodes = True
    bsdf_m = m_mort.node_tree.nodes.get("Principled BSDF")
    bsdf_m.inputs["Base Color"].default_value = (0.12, 0.13, 0.135, 1.0)
    bsdf_m.inputs["Roughness"].default_value = 0.97
    mats["mortar"] = m_mort

    # Natural woven jute rug (chunky matte dry fibers!)
    mats["jute"] = make_pbr_material(
        "Mat_Jute_Rug", cache_dir, "hessian_230",
        uv_scale=(1.25, 1.25), tint=(0.92, 0.85, 0.72), sat=0.90, val=0.92,
        rough_mult=0.30, rough_add=0.78, normal_strength=1.65, specular=0.06, ao_strength=0.90,
    )
    # Optical crystal architectural window glass (subtle reflection so interior never ghosts over forest!)
    mats["window_glass"] = make_glass_material("Mat_Window_Glass", ior=1.48, roughness=0.015, reflect_strength=0.038)

    # Hand-thrown matte charcoal-black Kyoto raku ceramic (real clay mineral micro-grain, ZERO plastic bowling-pin look!)
    mats["black_ceramic"] = make_pbr_material(
        "Mat_Black_Ceramic", cache_dir, "clay_plaster",
        uv_scale=(10.0, 10.0), tint=(0.24, 0.25, 0.25), sat=0.18, val=0.22,
        rough_mult=0.45, rough_add=0.48, normal_strength=0.65, specular=0.24, ao_strength=0.55,
    )

    mbr = bpy.data.materials.new("Mat_Brushed_Brass")
    mbr.use_nodes = True
    bsdf_br = mbr.node_tree.nodes.get("Principled BSDF")
    bsdf_br.inputs["Base Color"].default_value = (0.72, 0.56, 0.29, 1.0)
    bsdf_br.inputs["Metallic"].default_value = 0.88
    bsdf_br.inputs["Roughness"].default_value = 0.36
    mats["brass"] = mbr

    # Handmade mottled Wabi-Sabi matte stoneware glazes
    mats["stoneware_oat"] = make_pbr_material(
        "Mat_Stoneware_Oat", cache_dir, "clay_plaster",
        uv_scale=(2.4, 2.4), tint=(0.92, 0.88, 0.80), sat=0.52, val=1.38,
        rough_mult=0.45, rough_add=0.50, normal_strength=0.80, specular=0.22,
    )
    mats["stoneware_umber"] = make_pbr_material(
        "Mat_Stoneware_Umber", cache_dir, "clay_plaster",
        uv_scale=(2.4, 2.4), tint=(0.64, 0.57, 0.48), sat=0.56, val=0.88,
        rough_mult=0.45, rough_add=0.52, normal_strength=0.80, specular=0.22,
    )
    mats["stoneware_clay"] = make_pbr_material(
        "Mat_Stoneware_Clay", cache_dir, "clay_plaster",
        uv_scale=(2.4, 2.4), tint=(0.76, 0.66, 0.54), sat=0.70, val=1.12,
        rough_mult=0.45, rough_add=0.52, normal_strength=0.80, specular=0.22,
    )

    # Weathered cool brown-grey Kyoto sugi cedar bark (crisp furrowed matte bark, NOT smooth reddish chocolate!)
    mats["cedar_bark"] = make_pbr_material(
        "Mat_Cedar_Bark", cache_dir, "chinese_cedar_bark",
        uv_scale=(1.0, 1.0), tint=(0.78, 0.74, 0.68), sat=0.62, val=(0.92 if export_mode else 1.55),
        rough_mult=0.45, rough_add=0.62, normal_strength=1.40, specular=0.10, ao_strength=0.85,
    )
    mats["moss_velvet"] = make_pbr_material(
        "Mat_Moss_Velvet", cache_dir, "mossy_rock",
        uv_scale=(5.5, 5.5), tint=(0.45, 0.88, 0.26), sat=1.45, val=1.12,
        rough_mult=0.5, rough_add=0.54, normal_strength=1.35, specular=0.14, use_box_proj=True,
    )
    mats["pebbles"] = make_pbr_material(
        "Mat_River_Pebbles", cache_dir, "ganges_river_pebbles",
        uv_scale=(3.5, 3.5), tint=(0.88, 0.88, 0.85), sat=0.78, val=1.05,
        rough_mult=0.65, rough_add=0.05, normal_strength=1.1, specular=0.45,
    )
    mats["jar_pebbles"] = make_pbr_material(
        "Mat_Jar_Pebbles", cache_dir, "ganges_river_pebbles",
        uv_scale=(7.5, 3.2), tint=(0.98, 0.96, 0.92), sat=0.55, val=1.55,
        rough_mult=0.60, rough_add=0.08, normal_strength=1.25, specular=0.42,
    )
    mats["dark_soil"] = make_pbr_material(
        "Mat_Dark_Soil", cache_dir, "forrest_ground_01",
        uv_scale=(5.0, 3.0), tint=(0.30, 0.24, 0.18), sat=0.85, val=0.22,
        rough_mult=0.70, rough_add=0.35, normal_strength=1.45, specular=0.12,
    )

    # Baked real conifer & maple foliage branch alpha cards (luminous sunlit Kyoto emerald;
    # export_mode omits per-leaf milky mist so SceneKit applies uniform distant valley mist across bark + leaves!)
    cards_dir = os.path.join(cache_dir, "baked_cards")
    card_mist = 0.0 if export_mode else 0.50
    mats["cedar_card"] = make_alpha_card_material(
        "Mat_Cedar_Bough", os.path.join(cards_dir, "cedar_bough_single.png"),
        roughness=0.55, translucency=0.44, val=1.72, sat=1.18, aerial_mist=card_mist,
    )
    mats["maple_card"] = make_alpha_card_material(
        "Mat_Maple_Bough", os.path.join(cards_dir, "maple_bough_single.png"),
        roughness=0.46, translucency=0.48, val=1.88, sat=1.24, aerial_mist=card_mist,
    )

    # Multi-layer 3D Valley Terrain Material: Vertex-color blend of Wet River Pebbles + Mossy Forest Floor + Mossy Rock!
    vt = bpy.data.materials.new("Mat_Valley_Terrain")
    vt.use_nodes = True
    nt = vt.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1.6, 1.6, 1.0)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])

    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "TerrainMask"
    sep_vc = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(vc.outputs["Color"], sep_vc.inputs["Color"])

    def tex_img(asset_id, suf, cs="sRGB", scale=1.0):
        p = find_tex(cache_dir, asset_id, suf)
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = load_image(p, cs)
        if abs(scale - 1.0) > 1e-3:
            m2 = nt.nodes.new("ShaderNodeMapping")
            m2.inputs["Scale"].default_value = (scale, scale, 1.0)
            nt.links.new(mp.outputs["Vector"], m2.inputs["Vector"])
            nt.links.new(m2.outputs["Vector"], n.inputs["Vector"])
        else:
            nt.links.new(mp.outputs["Vector"], n.inputs["Vector"])
        return n

    fg_diff = tex_img("forrest_ground_01", "diffuse", "sRGB", 1.2)
    fg_nor = tex_img("forrest_ground_01", "nor_gl", "Non-Color", 1.2)
    mr_diff = tex_img("mossy_rock", "diffuse", "sRGB", 0.9)
    mr_nor = tex_img("mossy_rock", "nor_gl", "Non-Color", 0.9)
    pb_diff = tex_img("ganges_river_pebbles", "diffuse", "sRGB", 1.8)
    pb_nor = tex_img("ganges_river_pebbles", "nor_gl", "Non-Color", 1.8)

    # Dark wet creek pebbles so the streambed visible beneath clear water looks authentically damp & natural!
    pb_wet = nt.nodes.new("ShaderNodeHueSaturation")
    pb_wet.inputs["Value"].default_value = 0.36
    pb_wet.inputs["Saturation"].default_value = 0.72
    nt.links.new(pb_diff.outputs["Color"], pb_wet.inputs["Color"])

    # Enrich mossy forest ground into lush deep damp Kyoto woodland moss-green earth (NOT dead autumn brown!)
    fg_hsv = nt.nodes.new("ShaderNodeHueSaturation")
    fg_hsv.inputs["Hue"].default_value = 0.560
    fg_hsv.inputs["Saturation"].default_value = 1.25
    fg_hsv.inputs["Value"].default_value = 0.42
    nt.links.new(fg_diff.outputs["Color"], fg_hsv.inputs["Color"])
    fg_tint = nt.nodes.new("ShaderNodeMix")
    fg_tint.data_type = "RGBA"
    fg_tint.blend_type = "MULTIPLY"
    fg_tint.inputs["Factor"].default_value = 1.0
    fg_tint.inputs["B"].default_value = (0.58, 0.92, 0.46, 1.0)
    nt.links.new(fg_hsv.outputs["Color"], fg_tint.inputs["A"])

    mr_hsv = nt.nodes.new("ShaderNodeHueSaturation")
    mr_hsv.inputs["Hue"].default_value = 0.545
    mr_hsv.inputs["Saturation"].default_value = 1.28
    mr_hsv.inputs["Value"].default_value = 0.50
    nt.links.new(mr_diff.outputs["Color"], mr_hsv.inputs["Color"])
    mr_tint = nt.nodes.new("ShaderNodeMix")
    mr_tint.data_type = "RGBA"
    mr_tint.blend_type = "MULTIPLY"
    mr_tint.inputs["Factor"].default_value = 1.0
    mr_tint.inputs["B"].default_value = (0.62, 0.96, 0.48, 1.0)
    nt.links.new(mr_hsv.outputs["Color"], mr_tint.inputs["A"])

    mix_mg = nt.nodes.new("ShaderNodeMix")
    mix_mg.data_type = "RGBA"
    nt.links.new(sep_vc.outputs["Green"], mix_mg.inputs["Factor"])
    nt.links.new(fg_tint.outputs["Result"], mix_mg.inputs["A"])
    nt.links.new(mr_tint.outputs["Result"], mix_mg.inputs["B"])

    mix_col = nt.nodes.new("ShaderNodeMix")
    mix_col.data_type = "RGBA"
    nt.links.new(sep_vc.outputs["Red"], mix_col.inputs["Factor"])
    nt.links.new(mix_mg.outputs["Result"], mix_col.inputs["A"])
    nt.links.new(pb_wet.outputs["Color"], mix_col.inputs["B"])
    nt.links.new(mix_col.outputs["Result"], bsdf.inputs["Base Color"])

    # Matte forest floor (0.94) vs subtly damp river pebbles (0.52 — never mirror glossy!)
    mix_r = nt.nodes.new("ShaderNodeMapRange")
    mix_r.inputs["From Min"].default_value = 0.0
    mix_r.inputs["From Max"].default_value = 1.0
    mix_r.inputs["To Min"].default_value = 0.94
    mix_r.inputs["To Max"].default_value = 0.52
    nt.links.new(sep_vc.outputs["Red"], mix_r.inputs["Value"])
    nt.links.new(mix_r.outputs["Result"], bsdf.inputs["Roughness"])

    # Blended normal map
    mix_n1 = nt.nodes.new("ShaderNodeMix")
    mix_n1.data_type = "RGBA"
    nt.links.new(sep_vc.outputs["Green"], mix_n1.inputs["Factor"])
    nt.links.new(fg_nor.outputs["Color"], mix_n1.inputs["A"])
    nt.links.new(mr_nor.outputs["Color"], mix_n1.inputs["B"])
    mix_n2 = nt.nodes.new("ShaderNodeMix")
    mix_n2.data_type = "RGBA"
    nt.links.new(sep_vc.outputs["Red"], mix_n2.inputs["Factor"])
    nt.links.new(mix_n1.outputs["Result"], mix_n2.inputs["A"])
    nt.links.new(pb_nor.outputs["Color"], mix_n2.inputs["B"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = 1.05
    nt.links.new(mix_n2.outputs["Result"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    mats["valley_terrain"] = vt

    # Physical Mountain Stream Water Material: crystal-clear shallow forest stream showing submerged wet pebbles
    # + natural multi-scale ripples (readable at 4m!) + crisp bright whitewater cascade foam!
    wm = bpy.data.materials.new("Mat_Creek_Water")
    wm.use_nodes = True
    wnt = wm.node_tree
    wnt.nodes.clear()
    wout = wnt.nodes.new("ShaderNodeOutputMaterial")

    w_transp = wnt.nodes.new("ShaderNodeBsdfTransparent")
    w_transp.inputs["Color"].default_value = (0.82, 0.88, 0.80, 1.0)
    w_gloss = wnt.nodes.new("ShaderNodeBsdfGlossy")
    w_gloss.inputs["Color"].default_value = (0.90, 0.95, 0.92, 1.0)
    w_gloss.inputs["Roughness"].default_value = 0.025

    wtc = wnt.nodes.new("ShaderNodeTexCoord")
    wmp = wnt.nodes.new("ShaderNodeMapping")
    wmp.inputs["Scale"].default_value = (2.1, 0.85, 1.0)
    wnt.links.new(wtc.outputs["Object"], wmp.inputs["Vector"])

    wn1 = wnt.nodes.new("ShaderNodeTexNoise")
    wn1.inputs["Scale"].default_value = 3.8
    wn1.inputs["Detail"].default_value = 6.0
    wn1.inputs["Roughness"].default_value = 0.56
    wnt.links.new(wmp.outputs["Vector"], wn1.inputs["Vector"])

    wbump = wnt.nodes.new("ShaderNodeBump")
    wbump.inputs["Strength"].default_value = 0.28
    wbump.inputs["Distance"].default_value = 0.045
    wnt.links.new(wn1.outputs["Fac"], wbump.inputs["Height"])
    wnt.links.new(wbump.outputs["Normal"], w_gloss.inputs["Normal"])

    wlw = wnt.nodes.new("ShaderNodeLayerWeight")
    wlw.inputs["Blend"].default_value = 0.18
    wnt.links.new(wbump.outputs["Normal"], wlw.inputs["Normal"])
    w_ref_scale = wnt.nodes.new("ShaderNodeMath")
    w_ref_scale.operation = "MULTIPLY"
    w_ref_scale.inputs[1].default_value = 0.44
    wnt.links.new(wlw.outputs["Fresnel"], w_ref_scale.inputs[0])

    w_water_mix = wnt.nodes.new("ShaderNodeMixShader")
    wnt.links.new(w_ref_scale.outputs["Value"], w_water_mix.inputs["Fac"])
    wnt.links.new(w_transp.outputs["BSDF"], w_water_mix.inputs[1])
    wnt.links.new(w_gloss.outputs["BSDF"], w_water_mix.inputs[2])

    # Crisp sparkling whitewater cascades & frothy current ribbons driven by WaterFoam * stretched turbulence!
    wvc = wnt.nodes.new("ShaderNodeVertexColor")
    wvc.layer_name = "WaterFoam"
    wsep = wnt.nodes.new("ShaderNodeSeparateColor")
    wnt.links.new(wvc.outputs["Color"], wsep.inputs["Color"])

    wfoam_n = wnt.nodes.new("ShaderNodeTexNoise")
    wfoam_n.inputs["Scale"].default_value = 3.2
    wfoam_n.inputs["Detail"].default_value = 8.0
    wfoam_n.inputs["Roughness"].default_value = 0.65
    wnt.links.new(wmp.outputs["Vector"], wfoam_n.inputs["Vector"])

    wmult = wnt.nodes.new("ShaderNodeMath")
    wmult.operation = "MULTIPLY"
    wnt.links.new(wsep.outputs["Red"], wmult.inputs[0])
    wnt.links.new(wfoam_n.outputs["Fac"], wmult.inputs[1])

    wramp = wnt.nodes.new("ShaderNodeMapRange")
    wramp.inputs["From Min"].default_value = 0.24
    wramp.inputs["From Max"].default_value = 0.46
    wramp.inputs["To Min"].default_value = 0.0
    wramp.inputs["To Max"].default_value = 0.94
    wramp.clamp = True
    wnt.links.new(wmult.outputs["Value"], wramp.inputs["Value"])

    foam_bsdf = wnt.nodes.new("ShaderNodeBsdfPrincipled")
    foam_bsdf.inputs["Base Color"].default_value = (0.98, 0.99, 1.00, 1.0)
    foam_bsdf.inputs["Roughness"].default_value = 0.35

    wmix = wnt.nodes.new("ShaderNodeMixShader")
    wnt.links.new(wramp.outputs["Result"], wmix.inputs["Fac"])
    wnt.links.new(w_water_mix.outputs["Shader"], wmix.inputs[1])
    wnt.links.new(foam_bsdf.outputs["BSDF"], wmix.inputs[2])
    wnt.links.new(wmix.outputs["Shader"], wout.inputs["Surface"])
    mats["creek_water"] = wm

    return mats


# ---------------------------------------------------------------------------
# 4. World Lighting, Soft Atmospheric Gorge Mist & Cycles Metal GPU Setup
# ---------------------------------------------------------------------------

def setup_lighting_and_render(scene, cache_dir: str, samples=64):
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = (d.type == "METAL")
    scene.cycles.device = "GPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 8
    scene.cycles.diffuse_bounces = 4
    scene.cycles.glossy_bounces = 4
    scene.cycles.transmission_bounces = 8
    scene.cycles.transparent_max_bounces = 64
    scene.cycles.sample_clamp_indirect = 8.0

    # Cinematic filmic AgX color management — airy luminous Kinfolk daylight exposure!
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium Contrast"
    except Exception:
        pass
    scene.view_settings.exposure = 0.62

    # Real lush SUMMER green cedar woodland HDRI (forest_slope_2k.hdr — dappled green summer canopy,
    # NEVER dead brown winter grass!)
    world = bpy.data.worlds.new("KyotoWoodlandWorld")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 2.6

    env = nt.nodes.new("ShaderNodeTexEnvironment")
    hdri_path = os.path.join(cache_dir, "hdris/forest_slope_2k.hdr")
    if not os.path.exists(hdri_path):
        hdri_path = os.path.join(cache_dir, "hdris/blau_river_2k.hdr")
    env.image = load_image(hdri_path, "Linear Rec.709")

    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(110))
    nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], env.inputs["Vector"])
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])

    # Soft sunlit Kyoto woodland key sun illuminating creek cascades, mossy boulders & backlighting leaves!
    sun_d = bpy.data.lights.new("WoodlandSun", type="SUN")
    sun_d.energy = 7.2
    sun_d.color = (1.0, 0.98, 0.92)
    sun_d.angle = math.radians(20.0)
    sun_o = bpy.data.objects.new("WoodlandSun", sun_d)
    sun_o.rotation_euler = Euler((math.radians(48), math.radians(18), math.radians(-140)), "XYZ")
    scene.collection.objects.link(sun_o)

    # Skylight overhead softbox ABOVE the timber skylight curb (raised to Z=1.78 so curb keeps rich walnut grain!)
    sky_d = bpy.data.lights.new("SkylightArea", type="AREA")
    sky_d.shape = "RECTANGLE"
    sky_d.size = 0.90
    sky_d.size_y = 0.78
    sky_d.energy = 68.0
    sky_d.color = (0.96, 0.99, 0.97)
    sky_o = bpy.data.objects.new("SkylightArea", sky_d)
    sky_o.location = Vector((0.0, 0.17, 1.78))
    sky_o.visible_camera = False
    scene.collection.objects.link(sky_o)

    # Gentle restrained window bounce fill lights (keeps interior slightly warmer/deeper than the bright sunlit forest!)
    for wname, wloc, wrot, wenergy in [
        ("WindowFill_Rear",  (0.0, 0.98, 0.34),  (math.radians(95), 0, math.radians(180)), 22.0),
        ("WindowFill_Left",  (-1.14, -0.05, 0.34), (math.radians(95), 0, math.radians(-90)), 16.0),
        ("WindowFill_Right", ( 1.14, -0.05, 0.34), (math.radians(95), 0, math.radians(90)),  14.0),
    ]:
        wd = bpy.data.lights.new(wname, type="AREA")
        wd.shape = "RECTANGLE"
        wd.size = 1.85
        wd.size_y = 0.95
        wd.energy = wenergy
        wd.color = (0.93, 0.97, 0.94)
        wo = bpy.data.objects.new(wname, wd)
        wo.location = Vector(wloc)
        wo.rotation_euler = Euler(wrot, "XYZ")
        wo.visible_camera = False
        wo.visible_glossy = False
        scene.collection.objects.link(wo)


# ---------------------------------------------------------------------------
# 5. Stage B Export Pipeline: Cycles GI/AO Lightmap Baking + USDZ Optimization
# ---------------------------------------------------------------------------

def _save_numpy_srgb(arr_srgb_01: np.ndarray, path: str, file_format: str = "JPEG", quality: int = 84, has_alpha: bool = False):
    """Save a (H, W, 3|4) float32 array ALREADY in sRGB [0..1] directly via Blender without double-gamma."""
    h, w = arr_srgb_01.shape[:2]
    if arr_srgb_01.shape[2] == 3:
        rgba = np.ones((h, w, 4), dtype=np.float32)
        rgba[:, :, :3] = np.clip(arr_srgb_01, 0.0, 1.0)
    else:
        rgba = np.clip(arr_srgb_01, 0.0, 1.0).astype(np.float32)
    img = bpy.data.images.new("_tmp_save", width=w, height=h, alpha=has_alpha, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path
    img.file_format = file_format
    bpy.context.scene.render.image_settings.file_format = file_format
    bpy.context.scene.render.image_settings.color_mode = "RGBA" if has_alpha else "RGB"
    bpy.context.scene.render.image_settings.quality = quality
    img.save()
    bpy.data.images.remove(img)


def _linear_to_srgb(x: np.ndarray) -> np.ndarray:
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(np.maximum(x, 1e-8), 1.0 / 2.4) - 0.055)


def _srgb_to_linear(x: np.ndarray) -> np.ndarray:
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.04045, x / 12.92, np.power((x + 0.055) / 1.055, 2.4))


def _rgb_to_hsv_np(rgb: np.ndarray):
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    maxc = np.maximum(np.maximum(r, g), b)
    minc = np.minimum(np.minimum(r, g), b)
    v = maxc
    deltac = maxc - minc
    s = np.where(maxc > 1e-6, deltac / np.maximum(maxc, 1e-6), 0.0)
    h = np.zeros_like(maxc)
    mask = deltac > 1e-6
    rc = np.where(mask, (maxc - r) / np.maximum(deltac, 1e-6), 0.0)
    gc = np.where(mask, (maxc - g) / np.maximum(deltac, 1e-6), 0.0)
    bc = np.where(mask, (maxc - b) / np.maximum(deltac, 1e-6), 0.0)
    h = np.where(mask & (r == maxc), bc - gc, h)
    h = np.where(mask & (g == maxc), 2.0 + rc - bc, h)
    h = np.where(mask & (b == maxc), 4.0 + gc - rc, h)
    h = (h / 6.0) % 1.0
    return h, s, v


def _hsv_to_rgb_np(h: np.ndarray, s: np.ndarray, v: np.ndarray) -> np.ndarray:
    i = np.floor(h * 6.0).astype(np.int32) % 6
    f = (h * 6.0) - np.floor(h * 6.0)
    p = v * (1.0 - s)
    q = v * (1.0 - f * s)
    t = v * (1.0 - (1.0 - f) * s)
    out = np.zeros(h.shape + (3,), dtype=np.float32)
    for k, (a, b, c) in enumerate([(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)]):
        m = (i == k)
        out[m, 0] = a[m]
        out[m, 1] = b[m]
        out[m, 2] = c[m]
    return out


def _resize_rgba_np(arr: np.ndarray, target_size: int) -> np.ndarray:
    h, w, ch = arr.shape
    if h == target_size and w == target_size:
        return arr
    # Fast bilinear resize via Blender's native Image.scale
    tmp = bpy.data.images.new("_tmp_rs", width=w, height=h, alpha=(ch == 4), float_buffer=False)
    tmp.colorspace_settings.name = "Non-Color"
    if ch == 3:
        rgba = np.ones((h, w, 4), dtype=np.float32)
        rgba[:, :, :3] = arr
    else:
        rgba = arr.astype(np.float32)
    tmp.pixels.foreach_set(rgba.ravel())
    tmp.scale(target_size, target_size)
    out = np.empty(target_size * target_size * 4, dtype=np.float32)
    tmp.pixels.foreach_get(out)
    bpy.data.images.remove(tmp)
    out = out.reshape((target_size, target_size, 4))
    return out[:, :, :ch]


def _bake_interior_gi_lightmap(scene, cols: dict, out_jpg: str, size: int = 2048, samples: int = 36):
    """Add clean non-overlapping UV1 ('st1') atlas to all static interior meshes and bake Cycles Direct+Indirect GI/AO."""
    lm_objs = []
    for key in ("arch", "furn", "indoor_plants"):
        col = cols[key]
        for o in col.objects:
            if o.type != "MESH":
                continue
            n = o.name
            if "Glass" in n or "Skylight_Glass" in n:
                continue
            if any(tok in n for tok in ("Mister_Pump", "Mister_Spout", "Mister_Ring", "Stand1_Fern", "Stand2_Palm", "Bonsai_Pad", "ShelfBasket")):
                continue
            if o.data.users > 1:
                o.data = o.data.copy()
            lm_objs.append(o)

    print(f"[Stage B] Packing UV1 ('st1') lightmap atlas for {len(lm_objs)} interior meshes...")
    bpy.ops.object.select_all(action="DESELECT")
    for o in lm_objs:
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
        o.data.uv_layers[0].active_render = True
        uv1 = o.data.uv_layers.get("st1") or o.data.uv_layers.new(name="st1")
        o.data.uv_layers.active = uv1
        o.select_set(True)
    bpy.context.view_layer.objects.active = lm_objs[0]

    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(62.0), island_margin=0.015, correct_aspect=True)
    bpy.ops.object.mode_set(mode="OBJECT")

    lm_img = bpy.data.images.new("_Bake_InteriorLM", width=size, height=size, alpha=False, float_buffer=True)
    lm_img.colorspace_settings.name = "Linear Rec.709"

    touched_mats = set()
    temp_nodes = []
    for o in lm_objs:
        for mat in o.data.materials:
            if mat and mat.use_nodes and mat not in touched_mats:
                touched_mats.add(mat)
                nt = mat.node_tree
                tn = nt.nodes.new("ShaderNodeTexImage")
                tn.image = lm_img
                nt.nodes.active = tn
                temp_nodes.append((nt, tn))

    # Duplicate & join the 181 interior objects into ONE single temporary bake proxy mesh!
    # Preserves every object's exact world transform, materials & 'st1' UV islands while running
    # ONE single GPU bake + ONE single denoise pass (~25s instead of 181 separate passes!).
    bpy.context.view_layer.update()
    proxy_objs = []
    for o in lm_objs:
        dup = o.copy()
        dup.data = o.data.copy()
        dup.parent = None
        dup.matrix_world = o.matrix_world.copy()
        dup.data.uv_layers.active = dup.data.uv_layers.get("st1")
        scene.collection.objects.link(dup)
        proxy_objs.append(dup)
        o.hide_render = True

    bpy.ops.object.select_all(action="DESELECT")
    for p in proxy_objs:
        p.select_set(True)
    bpy.context.view_layer.objects.active = proxy_objs[0]
    bpy.ops.object.join()
    proxy = bpy.context.active_object
    proxy.name = "_TempInteriorBakeProxy"
    proxy.data.uv_layers.active = proxy.data.uv_layers.get("st1")

    prev_samples = scene.cycles.samples
    prev_tb = scene.cycles.transparent_max_bounces
    scene.cycles.samples = samples
    scene.cycles.transparent_max_bounces = 16
    scene.cycles.use_denoising = True
    scene.render.bake.use_pass_direct = True
    scene.render.bake.use_pass_indirect = True
    scene.render.bake.use_pass_color = False
    scene.render.bake.margin = 10
    scene.render.bake.margin_type = "EXTEND"
    scene.render.bake.use_clear = True

    print(f"[Stage B] Baking single-pass Cycles GI/AO Interior Lightmap ({size}x{size}, {samples} spp)...")
    bpy.ops.object.bake(type="DIFFUSE")

    # Remove temp proxy, unhide all 181 original objects, clean bake nodes & restore active UV0!
    proxy_mesh = proxy.data
    bpy.data.objects.remove(proxy, do_unlink=True)
    bpy.data.meshes.remove(proxy_mesh)
    for o in lm_objs:
        o.hide_render = False
        o.data.uv_layers.active = o.data.uv_layers[0]
        o.data.uv_layers[0].active_render = True
    for nt, tn in temp_nodes:
        nt.nodes.remove(tn)
    scene.cycles.samples = prev_samples
    scene.cycles.transparent_max_bounces = prev_tb

    # Normalize & softly tone-map irradiance into a rich SceneKit multiply map [0.26..1.0]
    buf = np.empty(size * size * 4, dtype=np.float32)
    lm_img.pixels.foreach_get(buf)
    rgba = buf.reshape((size, size, 4))
    rgb = np.maximum(rgba[:, :, :3], 0.0)
    luma = 0.2126 * rgb[:, :, 0] + 0.7152 * rgb[:, :, 1] + 0.0722 * rgb[:, :, 2]
    valid = luma > 1e-4
    ref_p90 = float(np.percentile(luma[valid], 90)) if np.any(valid) else 1.0
    print(f"[Stage B] Interior Lightmap linear p90={ref_p90:.3f}, median={float(np.median(luma[valid])):.3f}")

    norm = rgb / max(ref_p90, 0.05)
    # Keep subtle warm timber GI hue (50% toward neutral luma) so all 4 SceneKit lighting zones tint naturally
    nluma = (0.2126 * norm[:, :, 0] + 0.7152 * norm[:, :, 1] + 0.0722 * norm[:, :, 2])[..., None]
    norm = 0.52 * norm + 0.48 * nluma
    # Filmic soft rolloff + gentle shadow lift so under-desk & rafter shadows look velvety, never crushed
    mapped = norm / (0.36 * norm + 0.68)
    mapped = 0.28 + 0.72 * np.clip(mapped, 0.0, 1.0)
    srgb = _linear_to_srgb(mapped)
    _save_numpy_srgb(srgb, out_jpg, file_format="JPEG", quality=88, has_alpha=False)
    bpy.data.images.remove(lm_img)
    print(f"[Stage B] Saved Cycles Interior Lightmap -> {out_jpg}")


def _bake_terrain_to_usd(scene, tex_dir: str):
    """Bake 3-layer vertex-color terrain (pebbles + forest floor + mossy rock) + Cycles contact shadows into USD textures."""
    t_obj = bpy.data.objects.get("Exterior_Valley_Terrain")
    if not t_obj:
        return
    mesh = t_obj.data
    mat = mesh.materials[0]

    # Create non-overlapping [0..1] UV layer for baked terrain maps
    uv_baked = mesh.uv_layers.new(name="UV_TerrainBaked")
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            uv_baked.data[li].uv = ((co.x + 14.0) / 28.0, (co.y + 11.0) / 28.0)

    mesh.uv_layers[0].active_render = True
    mesh.uv_layers.active = uv_baked

    bpy.ops.object.select_all(action="DESELECT")
    t_obj.select_set(True)
    bpy.context.view_layer.objects.active = t_obj

    nt = mat.node_tree

    def bake_pass(btype, size, samples, pass_filter=None, colorspace="Linear Rec.709"):
        img = bpy.data.images.new(f"_TB_{btype}", width=size, height=size, alpha=False, float_buffer=True)
        img.colorspace_settings.name = colorspace
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = img
        nt.nodes.active = tn
        scene.cycles.samples = samples
        scene.cycles.use_denoising = (samples > 4)
        if pass_filter is not None:
            scene.render.bake.use_pass_direct = ("DIRECT" in pass_filter)
            scene.render.bake.use_pass_indirect = ("INDIRECT" in pass_filter)
            scene.render.bake.use_pass_color = ("COLOR" in pass_filter)
        scene.render.bake.margin = 8
        scene.render.bake.use_clear = True
        bpy.ops.object.bake(type=btype)
        nt.nodes.remove(tn)
        arr = np.empty(size * size * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        return arr.reshape((size, size, 4))[:, :, :3]

    print("[Stage B] Baking 3-layer Valley Terrain (2K Albedo + Contact GI + 1K Normal + 512 Roughness)...")
    prev_tb_t = scene.cycles.transparent_max_bounces
    scene.cycles.transparent_max_bounces = 16
    t_col = bake_pass("DIFFUSE", 2048, 1, pass_filter={"COLOR"})
    t_irr = bake_pass("DIFFUSE", 1024, 16, pass_filter={"DIRECT", "INDIRECT"})
    t_nor = bake_pass("NORMAL", 1024, 1, colorspace="Non-Color")
    t_rgh = bake_pass("ROUGHNESS", 512, 1, colorspace="Non-Color")
    scene.cycles.transparent_max_bounces = prev_tb_t

    # Upscale irradiance to 2048 and subtly ground boulders/ferns/trunks into terrain albedo
    irr_2k = _resize_rgba_np(t_irr, 2048)
    irr_l = 0.2126 * irr_2k[:, :, 0] + 0.7152 * irr_2k[:, :, 1] + 0.0722 * irr_2k[:, :, 2]
    p85 = float(np.percentile(irr_l[irr_l > 1e-4], 85)) if np.any(irr_l > 1e-4) else 1.0
    ao_factor = np.clip(irr_l / max(p85, 0.05), 0.0, 1.15)
    ao_factor = 0.45 + 0.55 * (ao_factor / (0.30 * ao_factor + 0.75))
    grounded_col = np.clip(t_col * ao_factor[..., None], 0.0, 1.0)

    p_col = os.path.join(tex_dir, "valley_terrain_albedo.jpg")
    p_nor = os.path.join(tex_dir, "valley_terrain_normal.jpg")
    p_rgh = os.path.join(tex_dir, "valley_terrain_rough.jpg")
    _save_numpy_srgb(_linear_to_srgb(grounded_col), p_col, "JPEG", quality=84)
    _save_numpy_srgb(np.clip(t_nor, 0.0, 1.0), p_nor, "JPEG", quality=86)
    _save_numpy_srgb(np.clip(t_rgh, 0.0, 1.0), p_rgh, "JPEG", quality=80)

    # Replace terrain UV with UV_TerrainBaked as primary UV0 and rebuild USD-native material
    old_uv = mesh.uv_layers[0]
    mesh.uv_layers.remove(old_uv)
    mesh.uv_layers[0].name = "UVMap"
    mesh.uv_layers[0].active = True
    mesh.uv_layers[0].active_render = True

    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    n_col = nt.nodes.new("ShaderNodeTexImage")
    n_col.image = load_image(p_col, "sRGB")
    nt.links.new(n_col.outputs["Color"], bsdf.inputs["Base Color"])

    n_rgh = nt.nodes.new("ShaderNodeTexImage")
    n_rgh.image = load_image(p_rgh, "Non-Color")
    nt.links.new(n_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    n_nor = nt.nodes.new("ShaderNodeTexImage")
    n_nor.image = load_image(p_nor, "Non-Color")
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = 0.95
    nt.links.new(n_nor.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])


def _flatten_all_materials_for_usd(scene, cache_dir: str, tex_dir: str):
    """Evaluate every procedural/color-graded material into compact USD-native ImageTexture -> PrincipledBSDF graphs."""
    print("[Stage B] Flattening PBR & foliage materials to compact USD-native textures...")

    # 1) Direct crisp TRUNK-FREE RGBA PNG foliage bough cards (cedar + maple) cropped to pure leafy sprays
    #    and graded to rich natural deep Kyoto summer woodland greens (ZERO grey sticks, ZERO dusty sage!)
    cards_dir = os.path.join(cache_dir, "baked_cards")
    card_specs = {
        # (src_png, rough, val_mul, sat_mul, res, bottom_crop_frac, linear_gamma, rgb_tint)
        "Mat_Cedar_Bough": (os.path.join(cards_dir, "cedar_bough_single.png"), 0.80, 0.88, 1.20, 640, 0.18, 1.18, (0.80, 1.00, 0.66)),
        "Mat_Maple_Bough": (os.path.join(cards_dir, "maple_bough_single.png"), 0.76, 0.94, 1.24, 640, 0.38, 1.16, (0.82, 1.00, 0.64)),
    }
    for mname, (src_png, rough, val_mul, sat_mul, res, crop_bot, gamma_pow, tint_rgb) in card_specs.items():
        mat = bpy.data.materials.get(mname)
        if not mat or not os.path.exists(src_png):
            continue
        src_img = load_image(src_png, "sRGB")
        sw, sh = src_img.size
        buf = np.empty(sw * sh * 4, dtype=np.float32)
        src_img.pixels.foreach_get(buf)
        rgba = buf.reshape((sh, sw, 4))
        # Crop out bottom vertical trunk/stick (row 0 = bottom in Blender!) -> pure delicate leafy boughs!
        y0 = int(sh * crop_bot)
        rgba_c = rgba[y0:, :, :]
        # Pad symmetrically horizontally to square before resizing so natural leaf proportions stay undistorted!
        ch, cw = rgba_c.shape[:2]
        if cw > ch:
            pad_top = (cw - ch) // 2
            pad_bot = cw - ch - pad_top
            sq = np.zeros((cw, cw, 4), dtype=np.float32)
            sq[pad_bot : pad_bot + ch, :, :] = rgba_c
        else:
            sq = rgba_c
        rgba = _resize_rgba_np(sq, res)
        # Grade RGB in linear space with photographic shadow contrast (gamma > 1 deepens leaf crevices!)
        rgb_lin = np.power(np.clip(rgba[:, :, :3], 0.0, 1.0), gamma_pow)
        h, s, v = _rgb_to_hsv_np(rgb_lin)
        rgb_g = _hsv_to_rgb_np(h, np.clip(s * sat_mul, 0.0, 1.0), np.clip(v * val_mul, 0.0, 1.0))
        rgb_g *= np.array(tint_rgb, dtype=np.float32)[None, None, :]
        out_rgba = np.empty((res, res, 4), dtype=np.float32)
        out_rgba[:, :, :3] = _linear_to_srgb(rgb_g)
        out_rgba[:, :, 3] = np.where(rgba[:, :, 3] > 0.42, 1.0, 0.0)
        out_png = os.path.join(tex_dir, f"{mname.lower()}_rgba.png")
        _save_numpy_srgb(out_rgba, out_png, file_format="PNG", has_alpha=True)

        nt = mat.node_tree
        nt.nodes.clear()
        out_n = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Roughness"].default_value = rough
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = 0.18
        ti = nt.nodes.new("ShaderNodeTexImage")
        ti.image = load_image(out_png, "sRGB")
        nt.links.new(ti.outputs["Color"], bsdf.inputs["Base Color"])
        nt.links.new(ti.outputs["Alpha"], bsdf.inputs["Alpha"])
        nt.links.new(bsdf.outputs["BSDF"], out_n.inputs["Surface"])

    # 2) Clean placeholder USD materials for Window Glass & Flowing Creek Water (overridden with Metal shaders in SceneKit!)
    wg = bpy.data.materials.get("Mat_Window_Glass")
    if wg:
        nt = wg.node_tree
        nt.nodes.clear()
        out_n = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Base Color"].default_value = (0.95, 0.99, 0.97, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.04
        bsdf.inputs["Alpha"].default_value = 0.12
        nt.links.new(bsdf.outputs["BSDF"], out_n.inputs["Surface"])

    cw = bpy.data.materials.get("Mat_Creek_Water")
    if cw:
        nt = cw.node_tree
        nt.nodes.clear()
        out_n = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Base Color"].default_value = (0.28, 0.42, 0.36, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.05
        bsdf.inputs["Alpha"].default_value = 0.65
        nt.links.new(bsdf.outputs["BSDF"], out_n.inputs["Surface"])

    # 3) Unit-quad Cycles 1-sample baker for EVERY remaining PBR material (exact HSV + Tint + AO + Roughness fidelity!)
    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(0.0, 0.0, -40.0))
    quad = bpy.context.active_object
    quad.name = "_TmpBakeQuad"
    # Ensure UV0 is exact [0, 1] x [0, 1]
    uv_q = quad.data.uv_layers[0]
    for poly in quad.data.polygons:
        for li, uv_pt in zip(poly.loop_indices, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]):
            uv_q.data[li].uv = uv_pt

    skip_mats = {
        "Mat_Valley_Terrain", "Mat_Cedar_Bough", "Mat_Maple_Bough",
        "Mat_Window_Glass", "Mat_Creek_Water", "Mat_Slate_Mortar",
        "Mat_Brushed_Brass",
    }
    hero_1k_mats = {
        "Mat_Walnut_Plank", "Mat_Walnut_Timber", "Mat_Diatom_Plaster",
        "Mat_Kyoto_Slate", "Mat_Jute_Rug", "Mat_Cedar_Bark",
    }

    # Pre-scan all mesh objects using each material so we can bake Mapping.Scale cleanly into mesh UV0
    mat_to_objs = {}
    for o in bpy.data.objects:
        if o.type == "MESH" and o != quad and not o.hide_render:
            for m in o.data.materials:
                if m:
                    mat_to_objs.setdefault(m.name, set()).add(o.data)

    for mat in list(bpy.data.materials):
        if mat.name in skip_mats or not mat.use_nodes or mat.users == 0:
            continue
        if mat.name not in mat_to_objs:
            continue
        nt = mat.node_tree
        bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if not bsdf:
            continue

        # Detect if material has alpha cutout (e.g. fern_02 glTF material!)
        alpha_linked = bsdf.inputs["Alpha"].is_linked
        alpha_img_node = None
        if alpha_linked:
            alpha_img_node = bsdf.inputs["Alpha"].links[0].from_node
            if alpha_img_node.type != "TEX_IMAGE":
                alpha_img_node = None

        # Detect existing normal map image & strength + mapping scale
        nor_src_img = None
        nor_strength = 0.8
        nmap_node = next((n for n in nt.nodes if n.type == "NORMAL_MAP"), None)
        if nmap_node:
            nor_strength = float(nmap_node.inputs["Strength"].default_value)
            if nmap_node.inputs["Color"].is_linked and nmap_node.inputs["Color"].links[0].from_node.type == "TEX_IMAGE":
                nor_src_img = nmap_node.inputs["Color"].links[0].from_node.image

        # If a Mapping node scales UVs (e.g. plaster 1.2, jute 1.25, stoneware 2.0), transfer scale to mesh UV0
        # so the baked texture tiles seamlessly at 1:1 with zero USDTransform2d dependency!
        mp_node = next((n for n in nt.nodes if n.type == "MAPPING"), None)
        if mp_node:
            sx = float(mp_node.inputs["Scale"].default_value[0])
            sy = float(mp_node.inputs["Scale"].default_value[1])
            if abs(sx - 1.0) > 1e-3 or abs(sy - 1.0) > 1e-3:
                for md in mat_to_objs.get(mat.name, ()):
                    if md.uv_layers:
                        uv0 = md.uv_layers[0]
                        for d in uv0.data:
                            d.uv.x *= sx
                            d.uv.y *= sy
                mp_node.inputs["Scale"].default_value = (1.0, 1.0, 1.0)

        # If material uses BOX projection (e.g. moss_velvet on kokedama), switch to UV on quad for clean 2D bake
        for n in nt.nodes:
            if n.type == "TEX_IMAGE":
                n.projection = "FLAT"
            elif n.type == "TEX_COORD" and mp_node:
                for lk in list(nt.links):
                    if lk.from_node == n and lk.to_node == mp_node:
                        nt.links.remove(lk)
                        nt.links.new(n.outputs["UV"], mp_node.inputs["Vector"])

        # Disconnect translucent mix temporarily if fern_02 was lifted with translucent shader, so DIFFUSE bake reads BSDF!
        out_node = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if out_node:
            nt.links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

        is_1k_hero = (
            mat.name in hero_1k_mats
            or "rock_moss" in mat.name.lower()
            or "fern" in mat.name.lower()
        )
        diff_res = 1024 if is_1k_hero else 512
        nor_res = 1024 if is_1k_hero else 512
        map_res = 512
        safe_name = "".join(c if c.isalnum() or c == "_" else "_" for c in mat.name).lower()

        quad.data.materials.clear()
        quad.data.materials.append(mat)
        bpy.ops.object.select_all(action="DESELECT")
        quad.select_set(True)
        bpy.context.view_layer.objects.active = quad

        def bake_quad(btype, res, pass_filter=None, colorspace="Linear Rec.709"):
            img = bpy.data.images.new(f"_QB_{safe_name}_{btype}", width=res, height=res, alpha=False, float_buffer=True)
            img.colorspace_settings.name = colorspace
            tn = nt.nodes.new("ShaderNodeTexImage")
            tn.image = img
            nt.nodes.active = tn
            scene.cycles.samples = 1
            scene.cycles.use_denoising = False
            if pass_filter is not None:
                scene.render.bake.use_pass_direct = False
                scene.render.bake.use_pass_indirect = False
                scene.render.bake.use_pass_color = True
            scene.render.bake.margin = 0
            scene.render.bake.use_clear = True
            bpy.ops.object.bake(type=btype)
            nt.nodes.remove(tn)
            arr = np.empty(res * res * 4, dtype=np.float32)
            img.pixels.foreach_get(arr)
            bpy.data.images.remove(img)
            return arr.reshape((res, res, 4))[:, :, :3]

        col_lin = bake_quad("DIFFUSE", diff_res, pass_filter={"COLOR"})
        rgh_val = bake_quad("ROUGHNESS", map_res, colorspace="Non-Color")

        if alpha_img_node and alpha_img_node.image:
            # Preserve exact alpha mask (e.g., fern_02 leaves) inside crisp RGBA PNG!
            ai = alpha_img_node.image
            aw, ah = ai.size
            abuf = np.empty(aw * ah * 4, dtype=np.float32)
            ai.pixels.foreach_get(abuf)
            a_arr = _resize_rgba_np(abuf.reshape((ah, aw, 4)), diff_res)[:, :, 3]
            out_rgba = np.empty((diff_res, diff_res, 4), dtype=np.float32)
            out_rgba[:, :, :3] = _linear_to_srgb(col_lin)
            out_rgba[:, :, 3] = np.where(a_arr > 0.35, 1.0, 0.0)
            p_diff = os.path.join(tex_dir, f"{safe_name}_diff.png")
            _save_numpy_srgb(out_rgba, p_diff, file_format="PNG", has_alpha=True)
        else:
            p_diff = os.path.join(tex_dir, f"{safe_name}_diff.jpg")
            _save_numpy_srgb(_linear_to_srgb(col_lin), p_diff, file_format="JPEG", quality=82, has_alpha=False)

        # Save roughness only if it varies across texels; otherwise scalar!
        rgh_gray = rgh_val[:, :, 0]
        rgh_std = float(np.std(rgh_gray))
        p_rgh = None
        if rgh_std > 0.018:
            p_rgh = os.path.join(tex_dir, f"{safe_name}_rough.jpg")
            _save_numpy_srgb(np.repeat(np.clip(rgh_gray, 0.0, 1.0)[..., None], 3, axis=2), p_rgh, "JPEG", quality=78)
        else:
            rgh_scalar = float(np.mean(rgh_gray))

        # Preserve crisp high-res normal relief (1024px on hero wood/plaster/slate/rocks/ferns/bark -> ZERO waxy blur!)
        p_nor = None
        if nor_src_img and nor_src_img.size[0] > 0:
            nw, nh = nor_src_img.size
            nbuf = np.empty(nw * nh * 4, dtype=np.float32)
            nor_src_img.pixels.foreach_get(nbuf)
            n_rgb = _resize_rgba_np(nbuf.reshape((nh, nw, 4))[:, :, :3], nor_res)
            p_nor = os.path.join(tex_dir, f"{safe_name}_nor.jpg")
            _save_numpy_srgb(np.clip(n_rgb, 0.0, 1.0), p_nor, "JPEG", quality=86)

        # Rebuild clean USD-native Principled BSDF graph
        nt.nodes.clear()
        o_n = nt.nodes.new("ShaderNodeOutputMaterial")
        b_n = nt.nodes.new("ShaderNodeBsdfPrincipled")
        nt.links.new(b_n.outputs["BSDF"], o_n.inputs["Surface"])

        t_c = nt.nodes.new("ShaderNodeTexImage")
        t_c.image = load_image(p_diff, "sRGB")
        nt.links.new(t_c.outputs["Color"], b_n.inputs["Base Color"])
        if alpha_img_node and alpha_img_node.image:
            nt.links.new(t_c.outputs["Alpha"], b_n.inputs["Alpha"])

        if p_rgh:
            t_r = nt.nodes.new("ShaderNodeTexImage")
            t_r.image = load_image(p_rgh, "Non-Color")
            nt.links.new(t_r.outputs["Color"], b_n.inputs["Roughness"])
        else:
            b_n.inputs["Roughness"].default_value = float(np.clip(rgh_scalar, 0.05, 0.98))

        if p_nor:
            t_n = nt.nodes.new("ShaderNodeTexImage")
            t_n.image = load_image(p_nor, "Non-Color")
            nm_n = nt.nodes.new("ShaderNodeNormalMap")
            nm_n.inputs["Strength"].default_value = min(1.0, nor_strength)
            nt.links.new(t_n.outputs["Color"], nm_n.inputs["Color"])
            nt.links.new(nm_n.outputs["Normal"], b_n.inputs["Normal"])

    bpy.data.objects.remove(quad, do_unlink=True)


def _render_equirect_sky_dome(scene, out_jpg: str):
    """Render our Cycles AgX Kyoto Woodland HDRI sky into a compact 2048x1024 equirectangular JPEG for SceneKit sky & IBL."""
    print(f"[Stage B] Rendering 2K Kyoto Woodland Sky Dome -> {out_jpg}")
    hidden = []
    for o in bpy.data.objects:
        if o.type == "MESH" and not o.hide_render:
            o.hide_render = True
            hidden.append(o)

    cam_d = bpy.data.cameras.new("_SkyPanoCam")
    cam_d.type = "PANO"
    cam_d.panorama_type = "EQUIRECTANGULAR"
    cam_o = bpy.data.objects.new("_SkyPanoCam", cam_d)
    cam_o.location = Vector((0.0, 0.0, 1.5))
    cam_o.rotation_euler = Euler((math.radians(90.0), 0.0, 0.0), "XYZ")
    scene.collection.objects.link(cam_o)
    scene.camera = cam_o

    prev_exp = scene.view_settings.exposure
    scene.view_settings.exposure = 0.25
    scene.cycles.samples = 4
    scene.cycles.use_denoising = False
    scene.render.resolution_x = 2048
    scene.render.resolution_y = 1024
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 86
    scene.render.filepath = out_jpg
    bpy.ops.render.render(write_still=True)

    scene.view_settings.exposure = prev_exp
    bpy.data.objects.remove(cam_o, do_unlink=True)
    bpy.data.cameras.remove(cam_d)
    for o in hidden:
        o.hide_render = False


def run_stage_b_export(scene, cache_dir: str, cols: dict, resources_dir: str, work_dir: str, bake_samples: int = 36):
    os.makedirs(resources_dir, exist_ok=True)
    tex_dir = os.path.join(work_dir, "export_textures")
    os.makedirs(tex_dir, exist_ok=True)

    # 1) Render 2K Kyoto Woodland Sky Dome JPEG from exact Cycles world lighting
    sky_jpg = os.path.join(resources_dir, "KyotoWoodland_Sky.jpg")
    _render_equirect_sky_dome(scene, sky_jpg)

    # 2) Bake 2K Cycles Direct+Indirect GI/AO Interior Lightmap onto UV1 ('st1') BEFORE modifying materials!
    lm_jpg = os.path.join(resources_dir, "KyotoPavilion_InteriorLightmap.jpg")
    _bake_interior_gi_lightmap(scene, cols, lm_jpg, size=2048, samples=bake_samples)

    # 3) Bake 3-layer Valley Terrain (Albedos + Contact GI + Normal + Roughness)
    _bake_terrain_to_usd(scene, tex_dir)

    # 4) Flatten every remaining procedural/graded PBR material into compact USD-native textures
    _flatten_all_materials_for_usd(scene, cache_dir, tex_dir)

    # 5) Remove _Prototypes collection & unused lights/cameras so USDZ contains pure runtime meshes + instances!
    proto_col = bpy.data.collections.get("_Prototypes")
    if proto_col:
        for o in list(proto_col.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(proto_col)
    for o in list(bpy.data.objects):
        if o.type in ("LIGHT", "CAMERA"):
            bpy.data.objects.remove(o, do_unlink=True)

    # Report exact runtime triangle & instancing budget
    total_tris = 0
    unique_tris = {}
    for o in bpy.data.objects:
        if o.type == "MESH":
            tr = sum(len(p.vertices) - 2 for p in o.data.polygons)
            total_tris += tr
            unique_tris[o.data.name] = tr
    print(f"[Stage B] Final export mesh budget: {total_tris:,} instanced tris ({sum(unique_tris.values()):,} unique tris across {len(unique_tris)} unique meshes)")

    usdz_path = os.path.join(resources_dir, "KyotoPavilion.usdz")
    bpy.ops.wm.usd_export(
        filepath=usdz_path,
        selected_objects_only=False,
        export_animation=False,
        export_uvmaps=True,
        rename_uvmaps=True,
        export_mesh_colors=True,
        export_normals=True,
        export_materials=True,
        use_instancing=True,
        generate_preview_surface=True,
        generate_materialx_network=False,
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
        export_textures_mode="NEW",
        overwrite_textures=True,
        export_lights=False,
        export_cameras=False,
        export_volumes=False,
        convert_world_material=False,
        triangulate_meshes=True,
        usdz_downscale_size="KEEP",
    )
    for p in (usdz_path, lm_jpg, sky_jpg):
        sz = os.path.getsize(p) / (1024.0 * 1024.0) if os.path.exists(p) else 0.0
        print(f"[Stage B] Output: {os.path.basename(p)} = {sz:.2f} MB")


# ---------------------------------------------------------------------------
# 6. Preview Camera Suite & Main Entry
# ---------------------------------------------------------------------------

def render_camera(scene, name, loc, target, lens_mm, res_x, res_y, out_path):
    cam_d = bpy.data.cameras.new(name)
    cam_d.lens = lens_mm
    cam_d.clip_start = 0.02
    cam_d.clip_end = 80.0
    cam_o = bpy.data.objects.new(name, cam_d)
    cam_o.location = Vector(loc)
    direction = Vector(target) - cam_o.location
    cam_o.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(cam_o)
    scene.camera = cam_o
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 92
    scene.render.filepath = out_path
    bpy.ops.render.render(write_still=True)
    print(f"Rendered {name} -> {out_path}")


def main():
    argv = sys.argv
    argv = argv[argv.index("--") + 1 :] if "--" in argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["preview", "export"], default="preview")
    parser.add_argument(
        "--cache-dir",
        default="/Users/dyyxs/.gemini/antigravity/brain/567749c6-8576-42a1-a5b3-1d335b7026a6/scratch/polyhaven_cache",
    )
    parser.add_argument(
        "--out-dir",
        default="/Users/dyyxs/.gemini/antigravity/brain/567749c6-8576-42a1-a5b3-1d335b7026a6/scratch/stage_a_renders",
    )
    parser.add_argument(
        "--resources-dir",
        default="/Users/dyyxs/项目/EcoBottle/App/EcoBottle/Resources",
    )
    parser.add_argument("--samples", type=int, default=64)
    args = parser.parse_args(argv)

    os.makedirs(args.out_dir, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene

    cols = {
        "arch": get_collection("Pavilion_Architecture"),
        "furn": get_collection("Pavilion_Furniture"),
        "indoor_plants": get_collection("Pavilion_IndoorPlants"),
        "exterior": get_collection("Exterior_KyotoValley"),
    }

    is_export = (args.mode == "export")
    mats = build_materials(args.cache_dir, export_mode=is_export)
    fern_protos = build_pavilion_interior(args.cache_dir, mats, cols, include_standin_bottle=(not is_export), export_mode=is_export)
    build_true_3d_exterior(args.cache_dir, mats, cols, fern_protos, export_mode=is_export)
    setup_lighting_and_render(scene, args.cache_dir, samples=args.samples)

    if is_export:
        run_stage_b_export(scene, args.cache_dir, cols, args.resources_dir, args.out_dir, bake_samples=args.samples)
        return

    # Save master .blend file so we can inspect, tweak, or run Stage B baking cleanly
    blend_path = os.path.join(args.out_dir, "kyoto_pavilion_master.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"Saved master blend: {blend_path}")

    if args.mode == "preview":
        # 1) Exact Concept C reference camera match (4:3 wide editorial architectural view:
        #    left glass + mossy boulder/cedar, recessed timber skylight & rafters overhead, rocky creek vista,
        #    right glass, compact walnut desk + stoneware/basket, AND all 3 rear-right plant stands clearly framed!)
        render_camera(
            scene, "Cam_HeroRefMatch",
            loc=(-0.36, -1.30, 0.25),
            target=(0.24, 0.85, 0.14),
            lens_mm=19.0,
            res_x=1152, res_y=864,
            out_path=os.path.join(args.out_dir, "stage_a_hero_ref_match.jpg"),
        )
        # 2) Left orbit proving real 3D creek, right sliding glass, and floor plant stands parallax
        render_camera(
            scene, "Cam_OrbitLeft",
            loc=(-0.82, -0.78, 0.24),
            target=(0.45, 0.65, 0.02),
            lens_mm=22.0,
            res_x=960, res_y=720,
            out_path=os.path.join(args.out_dir, "stage_a_orbit_left.jpg"),
        )
        # 3) Right orbit proving real 3D left mossy boulder bank & towering Japanese cedars
        render_camera(
            scene, "Cam_OrbitRight",
            loc=(0.82, -0.78, 0.24),
            target=(-0.45, 0.65, 0.02),
            lens_mm=22.0,
            res_x=960, res_y=720,
            out_path=os.path.join(args.out_dir, "stage_a_orbit_right.jpg"),
        )
        # 4) Exact iPhone portrait EcoBottle Desk framing!
        render_camera(
            scene, "Cam_iPhoneDesk",
            loc=(0.14, -0.64, 0.22),
            target=(0.0, 0.0, 0.09),
            lens_mm=34.0,
            res_x=720, res_y=1560,
            out_path=os.path.join(args.out_dir, "stage_a_iphone_desk.jpg"),
        )


if __name__ == "__main__":
    main()
