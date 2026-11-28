#!/usr/bin/env python3
"""Validate EcoBottle P0 species and substrates JSON files against schemas and domain invariants."""

import glob
import json
import math
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCHEMA_DIR = os.path.join(ROOT, "EcoCore", "data", "schema")
SPECIES_DIR = os.path.join(ROOT, "EcoCore", "data", "species")
SUBSTRATES_PATH = os.path.join(ROOT, "EcoCore", "data", "substrates.json")


def check_field_constraints(obj, field_rules, ctx, errors):
    for key, rule in field_rules.items():
        if key not in obj:
            errors.append(f"{ctx}: missing required field '{key}'")
            continue
        val = obj[key]
        expected_type = rule.get("type")
        if expected_type == "number":
            if isinstance(val, bool) or not isinstance(val, (int, float)):
                errors.append(f"{ctx}.{key}: expected number, got {type(val).__name__}")
                continue
            if not math.isfinite(val):
                errors.append(f"{ctx}.{key}: value is not finite")
                continue
            if "minimum" in rule and val < rule["minimum"]:
                errors.append(f"{ctx}.{key}: {val} < minimum {rule['minimum']}")
            if "maximum" in rule and val > rule["maximum"]:
                errors.append(f"{ctx}.{key}: {val} > maximum {rule['maximum']}")
        elif expected_type == "integer":
            if isinstance(val, bool) or not isinstance(val, int):
                errors.append(f"{ctx}.{key}: expected integer, got {type(val).__name__}")
                continue
            if "minimum" in rule and val < rule["minimum"]:
                errors.append(f"{ctx}.{key}: {val} < minimum {rule['minimum']}")
            if "maximum" in rule and val > rule["maximum"]:
                errors.append(f"{ctx}.{key}: {val} > maximum {rule['maximum']}")
        elif expected_type == "boolean":
            if not isinstance(val, bool):
                errors.append(f"{ctx}.{key}: expected boolean, got {type(val).__name__}")
        elif expected_type == "string":
            if not isinstance(val, str) or not val:
                errors.append(f"{ctx}.{key}: expected non-empty string")


def validate_species(errors):
    with open(os.path.join(SCHEMA_DIR, "species.schema.json"), "r", encoding="utf-8") as f:
        schema = json.load(f)

    files = sorted(glob.glob(os.path.join(SPECIES_DIR, "*.json")))
    if len(files) != 12:
        errors.append(f"Expected 12 species files in {SPECIES_DIR}, found {len(files)}")

    seen_ids = set()
    seen_plant_codes = set()
    seen_animal_codes = set()

    for path in files:
        name = os.path.basename(path)
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)

        for req in schema["required"]:
            if req not in data:
                errors.append(f"{name}: missing top-level field '{req}'")
        if data.get("schema_version") != 1:
            errors.append(f"{name}: schema_version must be 1")

        sid = data.get("id")
        if sid in seen_ids:
            errors.append(f"{name}: duplicate id '{sid}'")
        seen_ids.add(sid)

        if not isinstance(data.get("sources"), dict) or len(data["sources"]) == 0:
            errors.append(f"{name}: sources must be non-empty object")
        if not isinstance(data.get("param_ranges"), dict) or len(data["param_ranges"]) == 0:
            errors.append(f"{name}: param_ranges must be non-empty object")
        if not isinstance(data.get("to_tune"), list):
            errors.append(f"{name}: to_tune must be array")

        cat = data.get("category")
        code = data.get("species_code")
        params = data.get("params", {})

        if cat in ("plant", "moss", "trap_plant"):
            if code in seen_plant_codes:
                errors.append(f"{name}: duplicate plant species_code {code}")
            seen_plant_codes.add(code)
            check_field_constraints(params, schema["plant_required_params"], f"{name}.params", errors)

            if all(k in params for k in ("t_min_c", "t_opt_c", "t_max_c")):
                if not (params["t_min_c"] < params["t_opt_c"] < params["t_max_c"]):
                    errors.append(f"{name}: require t_min_c < t_opt_c < t_max_c")
            if all(k in params for k in ("light_comp_umol_m2_s", "light_sat_umol_m2_s")):
                if not (params["light_comp_umol_m2_s"] < params["light_sat_umol_m2_s"]):
                    errors.append(f"{name}: require light_comp < light_sat")
            if all(k in params for k in ("alloc_leaf", "alloc_stem", "alloc_root")):
                s = params["alloc_leaf"] + params["alloc_stem"] + params["alloc_root"]
                if abs(s - 1.0) > 1e-6:
                    errors.append(f"{name}: alloc_leaf+alloc_stem+alloc_root={s}, expected 1.0")
            if all(k in params for k in ("wfps_drought_threshold", "wfps_rot_threshold")):
                if not (params["wfps_drought_threshold"] < params["wfps_rot_threshold"]):
                    errors.append(f"{name}: require wfps_drought_threshold < wfps_rot_threshold")
        elif cat == "animal":
            if code in seen_animal_codes:
                errors.append(f"{name}: duplicate animal species_code {code}")
            seen_animal_codes.add(code)
            check_field_constraints(params, schema["animal_required_params"], f"{name}.params", errors)

            if all(k in params for k in ("t_min_c", "t_opt_c", "t_max_c")):
                if not (params["t_min_c"] < params["t_opt_c"] < params["t_max_c"]):
                    errors.append(f"{name}: require t_min_c < t_opt_c < t_max_c")
            if all(k in params for k in ("rh_min", "rh_opt", "rh_max")):
                if not (params["rh_min"] < params["rh_opt"] <= params["rh_max"]):
                    errors.append(f"{name}: require rh_min < rh_opt <= rh_max")
            if all(k in params for k in ("diet_mold_frac", "diet_litter_frac")):
                s = params["diet_mold_frac"] + params["diet_litter_frac"]
                if abs(s - 1.0) > 1e-6:
                    errors.append(f"{name}: diet_mold_frac+diet_litter_frac={s}, expected 1.0")
        else:
            errors.append(f"{name}: unknown category '{cat}'")

        for tune_key in data.get("to_tune", []):
            if tune_key not in params:
                errors.append(f"{name}: to_tune references unknown param '{tune_key}'")

    if len(seen_plant_codes) != 10:
        errors.append(f"Expected 10 plant/moss/trap_plant species, found {len(seen_plant_codes)}")
    if len(seen_animal_codes) != 2:
        errors.append(f"Expected 2 animal species, found {len(seen_animal_codes)}")


def validate_substrates(errors):
    with open(os.path.join(SCHEMA_DIR, "substrates.schema.json"), "r", encoding="utf-8") as f:
        schema = json.load(f)
    with open(SUBSTRATES_PATH, "r", encoding="utf-8") as f:
        data = json.load(f)

    if data.get("schema_version") != 1:
        errors.append("substrates.json: schema_version must be 1")
    subs = data.get("substrates", [])
    if len(subs) != 6:
        errors.append(f"substrates.json: expected 6 substrates, found {len(subs)}")

    seen_codes = set()
    req_fields = schema["substrate_required_fields"]
    param_rules = req_fields["params"]

    for sub in subs:
        sid = sub.get("id", "<unknown>")
        code = sub.get("substrate_code")
        if code in seen_codes:
            errors.append(f"substrates.json[{sid}]: duplicate substrate_code {code}")
        seen_codes.add(code)

        params = sub.get("params", {})
        check_field_constraints(params, param_rules, f"substrates[{sid}].params", errors)

        if all(k in params for k in ("water_holding_capacity", "porosity")):
            if params["water_holding_capacity"] > params["porosity"]:
                errors.append(f"substrates[{sid}]: water_holding_capacity > porosity")
        if all(k in params for k in ("initial_dpm_frac", "initial_rpm_frac", "initial_bio_frac", "initial_hum_frac")):
            s = (
                params["initial_dpm_frac"]
                + params["initial_rpm_frac"]
                + params["initial_bio_frac"]
                + params["initial_hum_frac"]
            )
            if abs(s - 1.0) > 1e-6:
                errors.append(f"substrates[{sid}]: RothC fractions sum to {s}, expected 1.0")
        if not isinstance(sub.get("sources"), dict) or len(sub["sources"]) == 0:
            errors.append(f"substrates[{sid}]: missing sources")


def main():
    errors = []
    validate_species(errors)
    validate_substrates(errors)
    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
    print("OK: All 12 species JSONs and 6 substrates validated successfully.")


if __name__ == "__main__":
    main()
