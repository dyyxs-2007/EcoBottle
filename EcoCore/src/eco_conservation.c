#include "eco_internal.h"
#include <assert.h>
#include <math.h>

static void compute_totals(
    const eco_world_t* w,
    double* out_carbon_g,
    double* out_oxygen_mol,
    double* out_water_equiv_g
) {
    double soil_org_c_g = 0.0;
    double soil_tox_gC = 0.0;
    double soil_water_g = 0.0;
    double soil_o2_mol = 0.0;

    for (int l = 0; l < ECO_SOIL_LAYERS; ++l) {
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                const eco_soil_cell_t* c = &w->soil[l][y][x];
                soil_org_c_g += c->dpm_gC + c->rpm_gC + c->bio_gC + c->hum_gC + c->root_gC;
                soil_tox_gC += c->tox_gC;
                soil_water_g += c->water_g;
                soil_o2_mol += c->pore_o2_mol;
            }
        }
    }

    double plant_c_g = 0.0;
    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        const eco_plant_state_t* p = &w->plants[i];
        plant_c_g += p->leaf_gC + p->stem_gC + p->root_gC + p->nsc_gC;
    }

    double mold_c_g = 0.0;
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            mold_c_g += w->mold_gC[y][x];
        }
    }

    double tox_total_gC = soil_tox_gC + w->charcoal_adsorbed_tox_gC;
    double org_c_total_g = soil_org_c_g + w->decor_wood_gC + plant_c_g
                         + w->springtail_gC + w->isopod_gC + w->snail_gC + w->predator_gC + mold_c_g;

    double co2_c_g = w->n_co2_mol * ECO_MOLAR_MASS_C;
    double total_carbon_g = co2_c_g + org_c_total_g + tox_total_gC;

    /* Stoichiometry:
     * CH2O (organic C) + O2 <-> CO2 + H2O.
     * Each mol of organic C carries 1 mol O and 1 mol H2O-equivalent.
     * Anaerobic toxin proxy (e.g. organic acid / reduced C) carries 2 mol H2O-equivalent per mol C.
     */
    double n_c_org_mol = org_c_total_g / ECO_MOLAR_MASS_C;
    double n_c_tox_mol = tox_total_gC / ECO_MOLAR_MASS_C;
    double n_h2o_phys_mol = w->n_h2o_vapor_mol
                          + (w->condensed_water_g + soil_water_g) / ECO_MOLAR_MASS_H2O;

    double total_oxygen_mol = 2.0 * (w->n_o2_mol + soil_o2_mol)
                            + 2.0 * w->n_co2_mol
                            + n_h2o_phys_mol
                            + n_c_org_mol;

    double total_water_equiv_g = (n_h2o_phys_mol + n_c_org_mol + 2.0 * n_c_tox_mol)
                               * ECO_MOLAR_MASS_H2O;

    *out_carbon_g = total_carbon_g;
    *out_oxygen_mol = total_oxygen_mol;
    *out_water_equiv_g = total_water_equiv_g;
}

static double safe_rel_err(double cur, double init) {
    double denom = fabs(init);
    if (denom < 1e-12) {
        return fabs(cur - init);
    }
    return fabs(cur - init) / denom;
}

void eco_conservation_init(eco_world_t* w) {
    compute_totals(w, &w->init_carbon_g, &w->init_oxygen_mol, &w->init_water_equiv_g);
}

void eco_conservation_compute(const eco_world_t* w, eco_conservation_report_t* out) {
    double cur_c = 0.0;
    double cur_o = 0.0;
    double cur_w = 0.0;
    compute_totals(w, &cur_c, &cur_o, &cur_w);

    out->initial_carbon_g = w->init_carbon_g;
    out->current_carbon_g = cur_c;
    out->rel_err_carbon = safe_rel_err(cur_c, w->init_carbon_g);

    out->initial_oxygen_mol = w->init_oxygen_mol;
    out->current_oxygen_mol = cur_o;
    out->rel_err_oxygen = safe_rel_err(cur_o, w->init_oxygen_mol);

    out->initial_water_equiv_g = w->init_water_equiv_g;
    out->current_water_equiv_g = cur_w;
    out->rel_err_water = safe_rel_err(cur_w, w->init_water_equiv_g);

    out->passed = (out->rel_err_carbon < ECO_CONSERVATION_REL_TOL &&
                   out->rel_err_oxygen < ECO_CONSERVATION_REL_TOL &&
                   out->rel_err_water < ECO_CONSERVATION_REL_TOL) ? 1 : 0;
    out->reserved = 0;
}

void eco_conservation_verify(const eco_world_t* w) {
    eco_conservation_report_t rep;
    eco_conservation_compute(w, &rep);
    (void)rep;
    assert(rep.passed == 1 && "Conservation law violated (relative error >= 1e-9)");
}

double eco_rxn_photosynthesis(eco_world_t* w, eco_soil_cell_t* water_src, double dn_mol) {
    if (!w || !water_src || dn_mol <= 0.0) return 0.0;
    double max_h2o_mol = water_src->water_g / ECO_MOLAR_MASS_H2O;
    if (dn_mol > w->n_co2_mol) dn_mol = w->n_co2_mol;
    if (dn_mol > max_h2o_mol) dn_mol = max_h2o_mol;
    if (dn_mol <= 0.0) return 0.0;

    w->n_co2_mol -= dn_mol;
    water_src->water_g -= dn_mol * ECO_MOLAR_MASS_H2O;
    if (water_src->water_g < 0.0) water_src->water_g = 0.0;
    w->n_o2_mol += dn_mol;
    return dn_mol * ECO_MOLAR_MASS_C;
}

double eco_rxn_aerobic_resp(
    eco_world_t* w,
    double* o2_pool_mol,
    double* water_dst_g,
    double req_gC,
    double* c_src_gC
) {
    if (!w || !o2_pool_mol || !c_src_gC || req_gC <= 0.0 || *c_src_gC <= 0.0) return 0.0;
    double dC = req_gC;
    if (dC > *c_src_gC) dC = *c_src_gC;
    double dn_mol = dC / ECO_MOLAR_MASS_C;
    if (dn_mol > *o2_pool_mol) dn_mol = *o2_pool_mol;
    if (dn_mol <= 0.0) return 0.0;

    dC = dn_mol * ECO_MOLAR_MASS_C;
    if (dC > *c_src_gC) dC = *c_src_gC;
    *c_src_gC -= dC;
    *o2_pool_mol -= dn_mol;
    if (*o2_pool_mol < 0.0) *o2_pool_mol = 0.0;
    w->n_co2_mol += dn_mol;
    if (water_dst_g) {
        *water_dst_g += dn_mol * ECO_MOLAR_MASS_H2O;
    } else {
        w->n_h2o_vapor_mol += dn_mol;
    }
    return dC;
}

double eco_rxn_anaerobic_ferment(eco_world_t* w, eco_soil_cell_t* cell, double req_gC, double* c_src_gC) {
    if (!w || !cell || !c_src_gC || req_gC <= 0.0 || *c_src_gC <= 0.0) return 0.0;
    double dC = (req_gC > *c_src_gC) ? *c_src_gC : req_gC;
    if (dC <= 0.0) return 0.0;

    double dn_half_mol = (0.5 * dC) / ECO_MOLAR_MASS_C;
    *c_src_gC -= dC;
    w->n_co2_mol += dn_half_mol;
    cell->tox_gC += 0.5 * dC;
    return dC;
}

double eco_rxn_oxidize_toxin(eco_world_t* w, eco_soil_cell_t* cell, double req_gC) {
    if (!w || !cell || req_gC <= 0.0 || cell->tox_gC <= 0.0) return 0.0;
    double dC = (req_gC > cell->tox_gC) ? cell->tox_gC : req_gC;
    double dn_mol = dC / ECO_MOLAR_MASS_C;
    double max_dn_o2 = 0.5 * cell->pore_o2_mol;
    if (dn_mol > max_dn_o2) dn_mol = max_dn_o2;
    if (dn_mol <= 0.0) return 0.0;

    dC = dn_mol * ECO_MOLAR_MASS_C;
    if (dC > cell->tox_gC) dC = cell->tox_gC;
    cell->tox_gC -= dC;
    cell->pore_o2_mol -= 2.0 * dn_mol;
    if (cell->pore_o2_mol < 0.0) cell->pore_o2_mol = 0.0;
    w->n_co2_mol += dn_mol;
    cell->water_g += 2.0 * dn_mol * ECO_MOLAR_MASS_H2O;
    return dC;
}
