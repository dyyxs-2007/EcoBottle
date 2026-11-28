# 「生态瓶」P1-c 敏感性分析、参数校准与多稳态验证报告

> 本报告基于 `EcoCore` C11 模拟内核（`ECO_ABI_VERSION = 1`）与 Python 调参台（`SALib 1.5.2` + `Optuna 5.0.0` + `scikit-learn 1.6.1`）的实测结果生成。所有已标定物种参数均已写回 `EcoCore/data/species/*.json` 并通过 Schema 校验。

---

## 一、Sobol 全局敏感性分析（`SALib`）

使用 Saltelli 采样（$N=128,\ D=13,\ \text{calc\_second\_order=False}$，共 **1,920 组** 60 天模拟），总样本 60 天平均存活率 `25.6%`，平均终态植物生物量 `0.403 gC`，平均崩溃日 `20.9 d`。

| 建瓶参数 | $S_1$ (存活) | $S_T$ (存活) | $S_1$ (生物量) | $S_T$ (生物量) | $S_1$ (崩溃日) | $S_T$ (崩溃日) | 结论 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `light_intensity_umol` | 0.354 | **0.542** | 0.308 | **0.502** | 0.441 | **0.655** | 核心主导 |
| `ambient_temp_c` | 0.240 | **0.437** | 0.217 | **0.442** | 0.168 | **0.261** | 核心主导 |
| `water_pore_ratio` | -0.022 | **0.250** | 0.018 | **0.320** | -0.002 | **0.184** | 核心主导（强交互） |
| `volume_L` | 0.052 | 0.146 | 0.052 | 0.132 | 0.027 | 0.112 | 显著 |
| `organic_rich_share` | 0.051 | 0.104 | 0.019 | 0.069 | 0.016 | 0.040 | 显著 |
| `substrate_thickness_cm` | -0.021 | 0.083 | 0.029 | 0.106 | -0.019 | 0.041 | 显著 |
| `charcoal_thickness_cm` | 0.020 | 0.083 | 0.025 | 0.064 | -0.015 | 0.038 | 显著 |
| `drainage_thickness_cm` | 0.000 | 0.042 | 0.038 | 0.055 | 0.049 | 0.080 | 显著 |
| `inorganic_aeration_share` | -0.032 | 0.062 | -0.005 | 0.053 | -0.025 | 0.018 | 显著 |
| `glass_thickness_mm` | 0.011 | 0.021 | 0.000 | 0.000 | 0.001 | 0.001 | 有效（存活交互） |
| `init_springtails` | 0.011 | 0.021 | 0.010 | 0.019 | -0.017 | 0.006 | 有效（控霉） |
| `decor_wood_gC` | 0.000 | **0.000** | 0.000 | **0.000** | 0.001 | **0.000** | **无效参数 ($S_T < 0.01$)** |
| `decor_stone_g` | 0.000 | **0.000** | 0.000 | **0.000** | -0.000 | **0.000** | **无效参数 ($S_T < 0.01$)** |

### 无效参数（$S_T < 0.01$）分析与加强耦合建议
1. **`decor_wood_gC`（沉木质量，$S_T \approx 3.2\times 10^{-5}$）**：
   - **原因**：目前沉木仅以 $0.18\ \text{yr}^{-1}$ 极慢速率转入表层惰性 `RPM` 库，既不增加表面活性 `DPM` 也不携带真菌微生境，因此在 60 天窗口内对死亡与生物量几无影响。
   - **加强建议**：在 `eco_soil_step` 中让沉木以 $70\%\ \text{RPM} + 30\%\ \text{DPM}$ 浸出并携带少量木腐菌/单宁缓释系数；同时为跳虫提供隐蔽栖息加成（提高局部环境容纳量 `carrying_capacity`）。
2. **`decor_stone_g`（石块质量，$S_T \approx 9.5\times 10^{-5}$）**：
   - **原因**：$0\text{–}1500\ \text{g}$ 石块热容仅 $0\text{–}1260\ \text{J/K}$，相对瓶内土壤水+空气热容占比有限，且热平衡时间常数在昼夜 12 小时周期下未跨过过热阈值边界。
   - **加强建议**：若选用石灰岩/火山岩可按石块类型耦合基质 $\text{pH}$ 缓冲或微孔蓄水能力，或提高热质系数并在窗边直晒边缘区域直接决定是否跨过 $44^\circ\text{C}$ 致死阈值。

> 图表见：[sobol_sensitivity.png](file:///Users/dyyxs/项目/EcoBottle/tools/tuner/outputs/sobol_sensitivity.png)

---

## 二、Optuna 物种参数标定与 KMeans 结局聚类

### 2.1 标定目标与结果达成
- **推荐新手配方 30 天存活率**（$\pm 3\%$ 初始扰动，$N=50$ 蒙特卡洛）：**`100.0%`**（目标 $> 85\%$，平均终态生物量比 `0.998`）。
- **均匀随机配方 30 天存活率**（覆盖全 10 种植物含陷阱植物，$N=200$）：**`26.5%`**（目标区间 `25%–40%`）。

### 2.2 写回 `EcoCore/data/species/*.json` 的待调参字段
| 物种 | 参数 | P0 初始值 | P1-c Optuna 标定值 | 所属 `param_ranges` |
| :--- | :--- | :---: | :---: | :---: |
| 网纹草 (`fittonia_albivenis`) | `pmax_ref_umol_m2_s` | 7.5 | **8.53** | `[5.0, 10.0]` |
| 网纹草 (`fittonia_albivenis`) | `r_maint_ref_per_day` | 0.015 | **0.0119** | — |
| 网纹草 (`fittonia_albivenis`) | `wfps_rot_threshold` | 0.84 | **0.80** | `[0.78, 0.90]` |
| 白发藓 (`leucobryum_glaucum`) | `pmax_ref_umol_m2_s` | 3.4 | **4.494** | `[2.2, 5.0]` |
| 白发藓 (`leucobryum_glaucum`) | `r_maint_ref_per_day` | 0.008 | **0.0103** | `[0.005, 0.012]` |
| 白发藓 (`leucobryum_glaucum`) | `t_max_c` | 29.0 | **28.4** | `[27.0, 32.0]` |
| 冷水花 (`pilea_cadierei`) | `pmax_ref_umol_m2_s` | 9.8 | **11.706** | `[7.0, 12.5]` |
| 冷水花 (`pilea_cadierei`) | `wfps_rot_threshold` | 0.80 | **0.829** | `[0.74, 0.86]` |
| 铁线蕨 (`adiantum_raddianum`) | `pmax_ref_umol_m2_s` | 6.8 | **8.662** | `[5.0, 9.0]` |
| 铁线蕨 (`adiantum_raddianum`) | `wfps_drought_threshold` | 0.32 | **0.287** | — |
| 卷柏 (`selaginella_kraussiana`) | `pmax_ref_umol_m2_s` | 5.8 | **4.672** | `[4.0, 8.0]` |
| 卷柏 (`selaginella_kraussiana`) | `wfps_drought_threshold` | 0.34 | **0.313** | `[0.28, 0.42]` |
| 跳虫 (`collembola_springtail`) | `grazing_rate_mgC_per_ind_day` | 0.012 | **0.0208** | `[0.006, 0.024]` |
| 跳虫 (`collembola_springtail`) | `r_intrinsic_per_day` | 0.14 | **0.199** | `[0.08, 0.22]` |
| 跳虫 (`collembola_springtail`) | `carrying_capacity_per_L` | 180.0 | **118.7** | `[100.0, 300.0]` |

### 2.3 KMeans ($k=5$) 结局形态聚类（Silhouette = `0.423`）
在 200 组随机配方的终态特征空间（含 6 小时采样捕获的日间峰值温度）上聚出 **5 种显著可区分的结局形态**（各簇占比均 $\ge 4.5\%$）：
1. **Cluster 1（健康稳态，n=54，27.0%）**：存活率 98%，终态生物量 `1.77 gC`，O₂ `20.9%`，`WFPS = 0.53`，峰值温度 `25.0°C`。
2. **Cluster 0（极端高温骤崩，n=47，23.5%）**：日间峰值温度 `53.9°C`，平均 `0.75` 天即触发热失控崩溃。
3. **Cluster 2（高湿积水腐败，n=44，22.0%）**：`WFPS = 0.81`，O₂ 降至 `7.2%`，平均第 `8.9` 天因厌氧毒素与缺氧崩溃。
4. **Cluster 3（干旱/弱光耗竭窒息，n=46，23.0%）**：`WFPS = 0.34`，O₂ 降至 `2.3%`，平均第 `6.7` 天因干旱饥饿与次生分解崩溃。
5. **Cluster 4（暖湿复合胁迫崩溃，n=9，4.5%）**：`maxT = 43.1°C` 叠加 `WFPS = 0.80`，平均第 `5.6` 天崩溃。

> 图表见：[outcome_clusters.png](file:///Users/dyyxs/项目/EcoBottle/tools/tuner/outputs/outcome_clusters.png)

---

## 三、多稳态分岔与 1% 孪生瓶实验

固定 3 L 无排水层柱形瓶（`charcoal = 0.2 cm`，网纹草 + 白发藓，同随机种子 `202601`），对初始浇水量 `100–640 mL` 做 65 点扫描：
- **四段稳态结构**：
  - `< 165 mL`：双株干旱崩溃（0 株存活）；
  - `170–185 mL`：网纹草枯死、白发藓单株存活；
  - `195–571 mL`：双株稳态吸引盆（终态生物量 `1.52–1.61 gC`）；
  - `> 574.2 mL`：越过厌氧腐败突变点 $W^* \approx 574.17\ \text{mL}$，活性炭约第 38 天吸附饱和后毒素累积击杀网纹草。
- **1% 孪生瓶实验**（完全相同 `seed = 202601`）：
  - **Twin A（`571.30 mL`）**：第 60 天维持 `2/2` 存活，总生物量 **`1.561 gC`**（`WFPS = 0.802`）。
  - **Twin B（`577.01 mL`，仅 `+1.0%`）**：第 `59.50` 天分岔，网纹草死亡，仅剩 `1/2` 存活，总生物量跌至 **`0.546 gC`**（`WFPS = 0.810`）。

> 图表见：[bifurcation_twin.png](file:///Users/dyyxs/项目/EcoBottle/tools/tuner/outputs/bifurcation_twin.png)

---

## 四、临界慢化（Critical Slowing Down）早期预警与内核实现

### 4.1 C11 内核实时计算方案（已集成进 `EcoCore/src/eco_events.c`）
1. 在 `eco_world_t` 中维护 `24h` 加权日均 CO₂ 环形缓冲 `co2_daily_ring[16]`（自动剔除昼夜光合—呼吸振荡周期）。
2. 当积累 $\ge 5$ 天日均数据时，每步取最近 $m \le 8$ 天窗口实时计算：
   - 归一化离散度：`csd_variance_score = clamp((CV - 0.06) / 0.25, 0, 1)`；
   - 滞后一阶自相关：`csd_ar1_score = (CV > 0.03) ? clamp((r1 - 0.20) / 0.70, 0, 1) : 0`；
   - 将 `0.5 * csd_variance_score + 0.5 * csd_ar1_score` 以 `0.20` 权重融合进 `eco_snapshot_t.critical_index`。

### 4.2 验证结果（40 天对比：健康对照 vs `595 mL` 慢速腐败崩溃瓶，第 21 天崩溃）
| 指标 | 早期基准窗口 (Day 7–13) | 崩溃前窗口 (Day 14–20) | 健康对照组峰值 | 变化结论 |
| :--- | :---: | :---: | :---: | :--- |
| 去趋势日均 CO₂ 方差 | `1.87 × 10³` | **`8.22 × 10⁵`** | — | 崩溃前抬升 **439×** |
| 去趋势 CO₂ 滞后自相关 AR(1) | `0.140` | **`0.206`** | — | 崩溃前显著上升 |
| 内核实时 `critical_index` | `0.035` | **`0.505`** | `0.082` | 崩溃前提前爬升，达健康对照 **6.2×** |

> 图表见：[early_warning.png](file:///Users/dyyxs/项目/EcoBottle/tools/tuner/outputs/early_warning.png)
