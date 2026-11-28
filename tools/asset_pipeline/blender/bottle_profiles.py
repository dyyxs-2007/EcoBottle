"""Pure-Python analytical double-walled bottle profiles and interior volume math (no bpy dependency)."""

import math


def bottle_profile(bottle_type, wall_thickness_cm=0.30, steps=48):
    """Return outer & inner (z_cm, r_cm) profile points plus analytical geometry metadata."""
    btype = bottle_type.lower()
    if btype not in ("sphere", "cylinder", "wine"):
        raise ValueError(f"Unsupported bottle_type '{bottle_type}'")

    inner_pts = []
    outer_pts = []
    base_thick_cm = wall_thickness_cm * 1.6

    if btype == "cylinder":
        r_in = 7.5
        h_in = 17.0
        neck_r = 5.2
        opening_cm = neck_r * 2.0
        for i in range(steps + 1):
            t = i / steps
            z = t * h_in
            if t < 0.85:
                r = r_in
            else:
                # Smooth shoulder tapering into wide mouth opening
                u = (t - 0.85) / 0.15
                s = u * u * (3.0 - 2.0 * u)
                r = r_in + (neck_r - r_in) * s
            inner_pts.append((z, r))
            outer_pts.append((z, r + wall_thickness_cm))

    elif btype == "sphere":
        r_sph = 9.0
        z_center = r_sph
        h_in = 16.8  # flattened base + top neck collar
        neck_r = 4.6
        opening_cm = neck_r * 2.0
        for i in range(steps + 1):
            t = i / steps
            z = t * h_in
            if t < 0.08:
                # Flat resting bottom transitioning into sphere
                u = t / 0.08
                r_base = 4.2
                r_cap = math.sqrt(max(0.0, r_sph * r_sph - (0.08 * h_in - z_center) ** 2))
                r = r_base + (r_cap - r_base) * (u * u * (3.0 - 2.0 * u))
            elif t <= 0.88:
                dz = z - z_center
                r = math.sqrt(max(0.2, r_sph * r_sph - dz * dz))
            else:
                u = (t - 0.88) / 0.12
                r_shoulder = math.sqrt(max(0.2, r_sph * r_sph - (0.88 * h_in - z_center) ** 2))
                s = u * u * (3.0 - 2.0 * u)
                r = r_shoulder + (neck_r - r_shoulder) * s
            inner_pts.append((z, r))
            outer_pts.append((z, r + wall_thickness_cm))

    else:  # wine
        r_body = 6.2
        h_in = 23.5
        neck_r = 2.6
        opening_cm = neck_r * 2.0
        for i in range(steps + 1):
            t = i / steps
            z = t * h_in
            if t < 0.58:
                r = r_body
            elif t < 0.78:
                u = (t - 0.58) / 0.20
                s = u * u * (3.0 - 2.0 * u)
                r = r_body + (neck_r - r_body) * s
            else:
                r = neck_r
            inner_pts.append((z, r))
            outer_pts.append((z, r + wall_thickness_cm))

    # Numerical integration of interior volume by frustum slices (cm^3 -> L)
    vol_cm3 = 0.0
    for i in range(len(inner_pts) - 1):
        z0, r0 = inner_pts[i]
        z1, r1 = inner_pts[i + 1]
        dz = z1 - z0
        vol_cm3 += (math.pi * dz / 3.0) * (r0 * r0 + r0 * r1 + r1 * r1)

    return {
        "bottle_type": btype,
        "wall_thickness_cm": wall_thickness_cm,
        "base_thickness_cm": base_thick_cm,
        "opening_diameter_cm": opening_cm,
        "interior_height_cm": inner_pts[-1][0],
        "interior_volume_L": vol_cm3 / 1000.0,
        "inner_profile_cm": [{"z_cm": round(z, 4), "r_cm": round(r, 4)} for z, r in inner_pts],
        "outer_profile_cm": [{"z_cm": round(z, 4), "r_cm": round(r, 4)} for z, r in outer_pts],
    }
