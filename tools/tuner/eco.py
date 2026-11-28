"""Python ctypes wrapper for EcoCore C11 simulation kernel."""

import ctypes
import glob
import json
import os

ECO_ABI_VERSION = 1
ECO_GRID_X = 8
ECO_GRID_Y = 8
ECO_SOIL_LAYERS = 3
ECO_MAX_PLANTS = 32
ECO_MAX_PLANT_SPECIES = 16
ECO_SUBSTRATE_COUNT = 6
ECO_ANIMAL_SPECIES_COUNT = 2
ECO_EVENT_QUEUE_CAP = 256

_REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEFAULT_DYLIB_PATH = os.path.join(_REPO_ROOT, "EcoCore", "build", "libecocore.dylib")
DEFAULT_DATA_DIR = os.path.join(_REPO_ROOT, "EcoCore", "data")


class EcoPlantSpecies(ctypes.Structure):
    _fields_ = [
        ("light_comp_umol_m2_s", ctypes.c_double),
        ("light_sat_umol_m2_s", ctypes.c_double),
        ("pmax_ref_umol_m2_s", ctypes.c_double),
        ("alpha_quantum_yield", ctypes.c_double),
        ("theta_curvature", ctypes.c_double),
        ("co2_comp_ppm", ctypes.c_double),
        ("co2_kc_ppm", ctypes.c_double),
        ("t_opt_c", ctypes.c_double),
        ("t_min_c", ctypes.c_double),
        ("t_max_c", ctypes.c_double),
        ("q10_resp", ctypes.c_double),
        ("r_maint_ref_per_day", ctypes.c_double),
        ("growth_eff", ctypes.c_double),
        ("alloc_leaf", ctypes.c_double),
        ("alloc_stem", ctypes.c_double),
        ("alloc_root", ctypes.c_double),
        ("max_height_cm", ctypes.c_double),
        ("max_canopy_radius_cm", ctypes.c_double),
        ("sla_cm2_per_gC", ctypes.c_double),
        ("wfps_rot_threshold", ctypes.c_double),
        ("wfps_drought_threshold", ctypes.c_double),
        ("shade_tolerance", ctypes.c_double),
        ("n_demand_mg_per_gC", ctypes.c_double),
        ("litter_cn_ratio", ctypes.c_double),
        ("dpm_rpm_ratio", ctypes.c_double),
        ("stomatal_cond_max", ctypes.c_double),
        ("species_code", ctypes.c_int32),
        ("is_moss", ctypes.c_int32),
        ("is_trap_plant", ctypes.c_int32),
        ("valid", ctypes.c_int32),
    ]


class EcoAnimalSpecies(ctypes.Structure):
    _fields_ = [
        ("t_opt_c", ctypes.c_double),
        ("t_min_c", ctypes.c_double),
        ("t_max_c", ctypes.c_double),
        ("rh_opt", ctypes.c_double),
        ("rh_min", ctypes.c_double),
        ("rh_max", ctypes.c_double),
        ("diet_mold_frac", ctypes.c_double),
        ("diet_litter_frac", ctypes.c_double),
        ("r_intrinsic_per_day", ctypes.c_double),
        ("o2_min_frac", ctypes.c_double),
        ("body_mass_mgC", ctypes.c_double),
        ("grazing_rate_mgC_per_ind_day", ctypes.c_double),
        ("assimilation_eff", ctypes.c_double),
        ("resp_rate_per_day", ctypes.c_double),
        ("carrying_capacity_per_L", ctypes.c_double),
        ("species_code", ctypes.c_int32),
        ("valid", ctypes.c_int32),
    ]


class EcoSubstrateSpec(ctypes.Structure):
    _fields_ = [
        ("water_holding_capacity", ctypes.c_double),
        ("porosity", ctypes.c_double),
        ("bulk_density_g_per_cm3", ctypes.c_double),
        ("initial_oc_gC_per_L", ctypes.c_double),
        ("initial_dpm_frac", ctypes.c_double),
        ("initial_rpm_frac", ctypes.c_double),
        ("initial_bio_frac", ctypes.c_double),
        ("initial_hum_frac", ctypes.c_double),
        ("initial_microbial_activity", ctypes.c_double),
        ("initial_mineral_n_mg_per_L", ctypes.c_double),
        ("ph", ctypes.c_double),
        ("drainage_rate", ctypes.c_double),
        ("substrate_code", ctypes.c_int32),
        ("valid", ctypes.c_int32),
    ]


class EcoPlantInit(ctypes.Structure):
    _fields_ = [
        ("x_cm", ctypes.c_double),
        ("y_cm", ctypes.c_double),
        ("init_leaf_gC", ctypes.c_double),
        ("init_stem_gC", ctypes.c_double),
        ("init_root_gC", ctypes.c_double),
        ("init_nsc_gC", ctypes.c_double),
        ("init_height_cm", ctypes.c_double),
        ("init_canopy_radius_cm", ctypes.c_double),
        ("species_index", ctypes.c_int32),
        ("reserved", ctypes.c_int32),
    ]


class EcoConfig(ctypes.Structure):
    _fields_ = [
        ("volume_L", ctypes.c_double),
        ("opening_diameter_cm", ctypes.c_double),
        ("glass_thickness_mm", ctypes.c_double),
        ("drainage_thickness_cm", ctypes.c_double),
        ("charcoal_thickness_cm", ctypes.c_double),
        ("substrate_thickness_cm", ctypes.c_double),
        ("substrate_fracs", ctypes.c_double * ECO_SUBSTRATE_COUNT),
        ("initial_water_mL", ctypes.c_double),
        ("initial_temp_c", ctypes.c_double),
        ("initial_rh", ctypes.c_double),
        ("ambient_temp_c", ctypes.c_double),
        ("light_intensity_umol", ctypes.c_double),
        ("decor_wood_gC", ctypes.c_double),
        ("decor_stone_g", ctypes.c_double),
        ("bottle_shape", ctypes.c_int32),
        ("drainage_type", ctypes.c_int32),
        ("barrier_type", ctypes.c_int32),
        ("light_pos", ctypes.c_int32),
        ("init_springtails", ctypes.c_int32),
        ("init_isopods", ctypes.c_int32),
        ("plant_count", ctypes.c_int32),
        ("param_version", ctypes.c_int32),
        ("plants", EcoPlantInit * ECO_MAX_PLANTS),
        ("plant_species", EcoPlantSpecies * ECO_MAX_PLANT_SPECIES),
        ("animal_species", EcoAnimalSpecies * ECO_ANIMAL_SPECIES_COUNT),
        ("substrates", EcoSubstrateSpec * ECO_SUBSTRATE_COUNT),
    ]


class EcoConservationReport(ctypes.Structure):
    _fields_ = [
        ("initial_carbon_g", ctypes.c_double),
        ("current_carbon_g", ctypes.c_double),
        ("rel_err_carbon", ctypes.c_double),
        ("initial_oxygen_mol", ctypes.c_double),
        ("current_oxygen_mol", ctypes.c_double),
        ("rel_err_oxygen", ctypes.c_double),
        ("initial_water_equiv_g", ctypes.c_double),
        ("current_water_equiv_g", ctypes.c_double),
        ("rel_err_water", ctypes.c_double),
        ("passed", ctypes.c_int32),
        ("reserved", ctypes.c_int32),
    ]


class EcoPlantSnapshot(ctypes.Structure):
    _fields_ = [
        ("x_cm", ctypes.c_double),
        ("y_cm", ctypes.c_double),
        ("leaf_gC", ctypes.c_double),
        ("stem_gC", ctypes.c_double),
        ("root_gC", ctypes.c_double),
        ("nsc_gC", ctypes.c_double),
        ("height_cm", ctypes.c_double),
        ("canopy_radius_cm", ctypes.c_double),
        ("leaf_area_cm2", ctypes.c_double),
        ("health", ctypes.c_double),
        ("water_stress", ctypes.c_double),
        ("light_stress", ctypes.c_double),
        ("toxin_stress", ctypes.c_double),
        ("intercepted_par", ctypes.c_double),
        ("id", ctypes.c_int32),
        ("species_index", ctypes.c_int32),
        ("alive", ctypes.c_int32),
        ("reserved", ctypes.c_int32),
    ]


class EcoSnapshot(ctypes.Structure):
    _fields_ = [
        ("sim_time_minutes", ctypes.c_double),
        ("step_count", ctypes.c_uint64),
        ("air_o2_frac", ctypes.c_double),
        ("air_co2_ppm", ctypes.c_double),
        ("air_rh", ctypes.c_double),
        ("air_temp_c", ctypes.c_double),
        ("glass_temp_c", ctypes.c_double),
        ("condensed_water_g", ctypes.c_double),
        ("n_o2_mol", ctypes.c_double),
        ("n_co2_mol", ctypes.c_double),
        ("n_h2o_vapor_mol", ctypes.c_double),
        ("total_soil_water_g", ctypes.c_double),
        ("mean_soil_wfps", ctypes.c_double),
        ("mean_soil_anaerobic", ctypes.c_double),
        ("mean_soil_tox_gC", ctypes.c_double),
        ("charcoal_remaining_frac", ctypes.c_double),
        ("mean_mold_coverage", ctypes.c_double),
        ("max_mold_coverage", ctypes.c_double),
        ("total_plant_carbon_g", ctypes.c_double),
        ("critical_index", ctypes.c_double),
        ("springtail_count", ctypes.c_int32),
        ("isopod_count", ctypes.c_int32),
        ("living_plant_count", ctypes.c_int32),
        ("plant_count", ctypes.c_int32),
        ("status", ctypes.c_int32),
        ("reserved", ctypes.c_int32),
        ("conservation", EcoConservationReport),
        ("plants", EcoPlantSnapshot * ECO_MAX_PLANTS),
        ("soil_wfps", ((ctypes.c_double * ECO_GRID_X) * ECO_GRID_Y) * ECO_SOIL_LAYERS),
        ("soil_anaerobic", ((ctypes.c_double * ECO_GRID_X) * ECO_GRID_Y) * ECO_SOIL_LAYERS),
        ("mold_coverage", (ctypes.c_double * ECO_GRID_X) * ECO_GRID_Y),
    ]


class EcoEvent(ctypes.Structure):
    _fields_ = [
        ("sim_time_minutes", ctypes.c_double),
        ("value", ctypes.c_double),
        ("dominant_flux_values", ctypes.c_double * 3),
        ("dominant_flux_ids", ctypes.c_int32 * 3),
        ("type", ctypes.c_int32),
        ("subject_index", ctypes.c_int32),
        ("reserved", ctypes.c_int32),
    ]


def load_ecocore_lib(dylib_path=DEFAULT_DYLIB_PATH):
    lib = ctypes.CDLL(dylib_path)

    lib.eco_abi_version.restype = ctypes.c_uint32
    lib.eco_sizeof_config.restype = ctypes.c_size_t
    lib.eco_sizeof_snapshot.restype = ctypes.c_size_t
    lib.eco_sizeof_event.restype = ctypes.c_size_t

    lib.eco_config_default.argtypes = [ctypes.POINTER(EcoConfig)]
    lib.eco_config_default.restype = None

    lib.eco_create.argtypes = [ctypes.POINTER(EcoConfig), ctypes.c_uint64]
    lib.eco_create.restype = ctypes.c_void_p

    lib.eco_step.argtypes = [ctypes.c_void_p, ctypes.c_double]
    lib.eco_step.restype = None

    lib.eco_advance.argtypes = [ctypes.c_void_p, ctypes.c_double, ctypes.c_double]
    lib.eco_advance.restype = None

    lib.eco_snapshot.argtypes = [ctypes.c_void_p, ctypes.POINTER(EcoSnapshot)]
    lib.eco_snapshot.restype = None

    lib.eco_poll_events.argtypes = [ctypes.c_void_p, ctypes.POINTER(EcoEvent), ctypes.c_int]
    lib.eco_poll_events.restype = ctypes.c_int

    lib.eco_conservation_check.argtypes = [ctypes.c_void_p, ctypes.POINTER(EcoConservationReport)]
    lib.eco_conservation_check.restype = None

    lib.eco_destroy.argtypes = [ctypes.c_void_p]
    lib.eco_destroy.restype = None

    assert lib.eco_abi_version() == ECO_ABI_VERSION, "EcoCore ABI version mismatch"
    assert lib.eco_sizeof_config() == ctypes.sizeof(EcoConfig), (
        f"EcoConfig size mismatch: C={lib.eco_sizeof_config()} vs Py={ctypes.sizeof(EcoConfig)}"
    )
    assert lib.eco_sizeof_snapshot() == ctypes.sizeof(EcoSnapshot), (
        f"EcoSnapshot size mismatch: C={lib.eco_sizeof_snapshot()} vs Py={ctypes.sizeof(EcoSnapshot)}"
    )
    assert lib.eco_sizeof_event() == ctypes.sizeof(EcoEvent), (
        f"EcoEvent size mismatch: C={lib.eco_sizeof_event()} vs Py={ctypes.sizeof(EcoEvent)}"
    )
    return lib


def load_data_into_config(cfg, data_dir=DEFAULT_DATA_DIR):
    """Populate plant_species, animal_species, and substrates from P0 JSON files."""
    species_dir = os.path.join(data_dir, "species")
    for path in sorted(glob.glob(os.path.join(species_dir, "*.json"))):
        with open(path, "r", encoding="utf-8") as f:
            doc = json.load(f)
        code = int(doc["species_code"])
        cat = doc["category"]
        p = doc["params"]
        if cat in ("plant", "moss", "trap_plant"):
            dst = cfg.plant_species[code]
            dst.species_code = code
            dst.is_moss = 1 if p["is_moss"] else 0
            dst.is_trap_plant = 1 if p["is_trap_plant"] else 0
            dst.valid = 1
            for field, ctype in EcoPlantSpecies._fields_:
                if ctype is ctypes.c_double and field in p:
                    setattr(dst, field, float(p[field]))
        elif cat == "animal":
            dst = cfg.animal_species[code]
            dst.species_code = code
            dst.valid = 1
            for field, ctype in EcoAnimalSpecies._fields_:
                if ctype is ctypes.c_double and field in p:
                    setattr(dst, field, float(p[field]))

    sub_path = os.path.join(data_dir, "substrates.json")
    with open(sub_path, "r", encoding="utf-8") as f:
        sub_doc = json.load(f)
    for item in sub_doc["substrates"]:
        code = int(item["substrate_code"])
        p = item["params"]
        dst = cfg.substrates[code]
        dst.substrate_code = code
        dst.valid = 1
        for field, ctype in EcoSubstrateSpec._fields_:
            if ctype is ctypes.c_double and field in p:
                setattr(dst, field, float(p[field]))


def snapshot_to_record(snap):
    """Flatten scalar metrics of an EcoSnapshot into a dict suitable for tabular export."""
    return {
        "sim_time_minutes": snap.sim_time_minutes,
        "sim_days": snap.sim_time_minutes / 1440.0,
        "step_count": int(snap.step_count),
        "air_o2_frac": snap.air_o2_frac,
        "air_co2_ppm": snap.air_co2_ppm,
        "air_rh": snap.air_rh,
        "air_temp_c": snap.air_temp_c,
        "glass_temp_c": snap.glass_temp_c,
        "condensed_water_g": snap.condensed_water_g,
        "total_soil_water_g": snap.total_soil_water_g,
        "mean_soil_wfps": snap.mean_soil_wfps,
        "mean_soil_anaerobic": snap.mean_soil_anaerobic,
        "mean_soil_tox_gC": snap.mean_soil_tox_gC,
        "charcoal_remaining_frac": snap.charcoal_remaining_frac,
        "mean_mold_coverage": snap.mean_mold_coverage,
        "max_mold_coverage": snap.max_mold_coverage,
        "springtail_count": int(snap.springtail_count),
        "isopod_count": int(snap.isopod_count),
        "total_plant_carbon_g": snap.total_plant_carbon_g,
        "living_plant_count": int(snap.living_plant_count),
        "status": int(snap.status),
        "critical_index": snap.critical_index,
        "rel_err_carbon": snap.conservation.rel_err_carbon,
        "rel_err_oxygen": snap.conservation.rel_err_oxygen,
        "rel_err_water": snap.conservation.rel_err_water,
        "conservation_passed": bool(snap.conservation.passed),
    }


def to_dataframe(records):
    """Convert a list of snapshot dicts to pandas.DataFrame (requires pandas)."""
    try:
        import pandas as pd
    except ImportError as exc:
        raise ImportError(
            "pandas is not installed in this Python environment. "
            "Install pandas (e.g. pip3 install pandas) to use to_dataframe(), "
            "or use run_trajectory() directly for list-of-dicts records."
        ) from exc
    return pd.DataFrame(records)


class EcoSimulation:
    """High-level context-managed Python wrapper around eco_world_t."""

    def __init__(self, cfg=None, seed=42, load_json_data=True, dylib_path=DEFAULT_DYLIB_PATH):
        self.lib = load_ecocore_lib(dylib_path)
        if cfg is None:
            cfg = EcoConfig()
            self.lib.eco_config_default(ctypes.byref(cfg))
            if load_json_data:
                load_data_into_config(cfg)
        self.cfg = cfg
        self._world = self.lib.eco_create(ctypes.byref(self.cfg), ctypes.c_uint64(seed))
        if not self._world:
            raise RuntimeError("eco_create returned NULL")

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_val, exc_tb):
        self.close()

    def close(self):
        if getattr(self, "_world", None):
            self.lib.eco_destroy(self._world)
            self._world = None

    def __del__(self):
        self.close()

    def step(self, dt_minutes=10.0):
        self.lib.eco_step(self._world, ctypes.c_double(dt_minutes))

    def advance(self, total_minutes, max_dt=10.0):
        self.lib.eco_advance(self._world, ctypes.c_double(total_minutes), ctypes.c_double(max_dt))

    def snapshot(self):
        snap = EcoSnapshot()
        self.lib.eco_snapshot(self._world, ctypes.byref(snap))
        return snap

    def poll_events(self, max_events=64):
        buf = (EcoEvent * max_events)()
        count = self.lib.eco_poll_events(self._world, buf, max_events)
        return [buf[i] for i in range(count)]

    def conservation_report(self):
        rep = EcoConservationReport()
        self.lib.eco_conservation_check(self._world, ctypes.byref(rep))
        return rep

    def run_trajectory(self, days=30.0, dt_minutes=10.0, sample_every_minutes=60.0):
        """Advance simulation and return flat snapshot records at regular intervals."""
        total_minutes = days * 1440.0
        elapsed = 0.0
        records = [snapshot_to_record(self.snapshot())]
        while elapsed < total_minutes - 1e-9:
            chunk = min(sample_every_minutes, total_minutes - elapsed)
            self.advance(chunk, max_dt=dt_minutes)
            elapsed += chunk
            records.append(snapshot_to_record(self.snapshot()))
        return records

    def run_dataframe(self, days=30.0, dt_minutes=10.0, sample_every_minutes=60.0):
        return to_dataframe(self.run_trajectory(days, dt_minutes, sample_every_minutes))
