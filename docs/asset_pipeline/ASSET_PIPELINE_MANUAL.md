# 「生态瓶」(EcoBottle) P3 真实素材制作与处理手册

> 核心原则：**扫描“不透明的东西”、建模“透明的东西”、程序化“会生长的东西”**，全流程不使用 AI 生成贴图。

---

## 1. 不透明物件扫描规范（Object Capture）

适用对象：**石头、沉木、书桌、书本、台灯**。

### 1.1 拍摄环境与设备规范
- **光源**：阴天室外散射光，或室内使用柔光箱 / 反射伞漫射光，**严禁强烈硬阴影与高光反光**。
- **转台拍摄法**（石头、沉木等中小物件）：
  - 使用纯色哑光背景（中灰或哑光黑/白布），固定相机高度与曝光锁定（AE/AF Lock），开启 RAW / HEIC 最高画质。
  - 每次旋转 `10°–15°`（一圈 24–36 张），至少拍摄 **3 个仰角高度**（平视 `0°`、俯视 `30°`、高俯视 `60°`），相邻照片重叠率 **≥ 70%**；总张数建议 `60–120` 张。
  - **遮挡与翻面处理**：若需扫描底部，翻面后使用完全相同的均匀散射光再拍一圈，并开启对象遮罩（`objectMasking = true`）。
- **大件场景物件**（书桌、台灯）：绕物体以环绕步进方式拍摄，避免镜面/金属强反光（台灯金属罩可轻喷哑光消光剂或后期在 Blender 单独替换金属材质）。

### 1.2 Mac 端批量重建与减面烘焙
1. 使用 Swift 命令行工具 `EcoCaptureCLI` 批量调用 RealityKit `PhotogrammetrySession` 输出原始高模 `.usdz`：
   ```bash
   cd tools/asset_pipeline/object_capture_cli
   swift run EcoCaptureCLI ~/RawScans ~/ProcessedScans --detail medium --ordering sequential --sensitivity normal
   ```
2. 使用 Blender 自动化脚本减面（手机端单个物件 **≤ 20,000 三角形**）、自动展 UV、将高模法线烘焙到低模并导出 `1K/2K` 贴图与 `.usdz`：
   ```bash
   blender -b -P tools/asset_pipeline/blender/process_scan.py -- \
     --input ~/ProcessedScans/driftwood_01.usdz \
     --outdir ~/ReadyAssets/Props \
     --max-tris 20000 --tex-size 2048
   ```
3. 将导出的 `.usdz` 拖入 Xcode 或 Quick Look 验证 SceneKit 可正常加载与 PBR 法线方向正确。

---

## 2. 叶片平板扫描流程（最关键素材）

适用对象：**网纹草、冷水花、铁线蕨、卷柏、袖珍椰子、薜荔** 等真实叶片。

### 2.1 双面扫描操作步骤
1. 选取健康、展平的新鲜叶片（每物种采样 3–6 片不同大小与叶脉形态），拭净表面水珠。
2. **正面漫反射扫描**：将叶片叶背朝上、叶面贴紧平板扫描仪玻璃板，压上**纯白哑光背板**，设定 **600 DPI**（微叶苔藓可用 1200 DPI），关闭自动锐化与自动色彩增强，输出无损 PNG（如 `fittonia_diffuse.png`）。
3. **背光透光扫描**：保持叶片位置**完全不动**，掀开白背板，在叶片上方放置一块均匀亮度平板灯（或纯白 iPad 最高亮度屏幕）关闭室内灯光再次扫描，输出 `fittonia_backlit.png`。

### 2.2 自动抠图、法线生成与图集打包
使用 `process_leaves.py` 自动完成去背景 Alpha、透光贴图、高度/切线空间法线生成及 2 的幂次图集打包：
```bash
.venv/bin/python tools/asset_pipeline/leaf_scanner/process_leaves.py \
  --species fittonia_albivenis \
  --diffuse ~/RawScans/fittonia_diffuse.png \
  --backlit ~/RawScans/fittonia_backlit.png \
  --outdir ~/ReadyAssets/Leaves/fittonia_albivenis \
  --dpi 600 --atlas-size 1024
```
产物包括：`albedo_atlas.png`（RGBA）、`normal_atlas.png`、`transmittance_atlas.png` 及 `atlas_meta.json`（含每个叶片的像素坐标、UV 矩形与真实厘米尺寸，供 `EBPlantGeometry` 程序化叶序排布读取）。

---

## 3. 苔藓与土壤剖面无缝贴图

1. **微距拍摄**：对每种基质（泥炭、椰糠、赤玉土、腐叶土、河沙、林下土）及白发藓/大灰藓在垂直 90° 柔和漫射光下拍摄微距照片（RAW 转 PNG）。
2. **去光照（Delighting）与无缝平铺**：使用 `make_seamless.py` 消除暗角与光照不均，执行中心交叉淡入平铺并生成法线图：
   ```bash
   .venv/bin/python tools/asset_pipeline/textures/make_seamless.py \
     --input ~/RawScans/peat_macro.png \
     --outdir ~/ReadyAssets/Textures/peat_moss \
     --size 1024
   ```

---

## 4. 玻璃瓶建模规范（Blender 旋转体）

> [!WARNING]
> **为什么不能扫描玻璃？** 摄影测量（Object Capture）依赖表面漫反射特征点跨视角匹配；透明、折射与高反光玻璃表面会导致特征匹配失效或空洞破面，必须手工旋转体建模。

- 运行 `generate_bottles.py` 在 Blender 中自动生成三种标准双层壁瓶型（**球形 `sphere`、柱形 `cylinder`、酒瓶 `wine`**）：
  ```bash
  blender -b -P tools/asset_pipeline/blender/generate_bottles.py -- --outdir ~/ReadyAssets/Bottles
  ```
- **建模硬性规范**：
  1. **双层壁结构**：包含外表面（折射与菲涅尔反射）与内表面（正确玻璃壁厚 `2.5–3.5 mm`），底部厚度适当加厚以体现真实玻璃沉淀感。
  2. **冷凝专用 UV**：瓶身圆柱投影 UV 连续展开（`U ∈ [0,1]` 环绕，`V ∈ [0,1]` 自底向上），供 P4 冷凝雾气与重力滑落水珠 Shader 直接采样。
  3. **内部体积数据**：随模型输出 `bottle_<type>_volume.json`（内径高度轮廓曲线、总内腔容积 L、瓶口内径），供 P5 建瓶摆放碰撞检测使用。

---

## 5. 环境光 HDRI

- **Poly Haven CC0 筛选**：优先选择室内书桌/窗边自然光 HDRI（例如 `photo_studio_loft_hall`、`wooden_lounge`、`studio_small_09`），下载 `2K EXR/HDR` 版本并做色调微调以匹配桌面温湿度氛围。
- **自拍书桌 HDRI**：可用手机全景/鱼眼连拍多档包围曝光（`-2 EV / 0 EV / +2 EV`）在 PTGui 或 Blender 合成真实书桌光照贴图。

---

## 6. 命名与目录规范

```text
Assets/
├── Bottles/
│   ├── bottle_sphere.usdz + bottle_sphere_volume.json
│   ├── bottle_cylinder.usdz + bottle_cylinder_volume.json
│   └── bottle_wine.usdz + bottle_wine_volume.json
├── Leaves/<species_id>/
│   ├── albedo_atlas.png
│   ├── normal_atlas.png
│   ├── transmittance_atlas.png
│   └── atlas_meta.json
├── Props/
│   └── prop_<name>_{albedo,normal,roughness}.png + prop_<name>.usdz
├── Substrates/
│   └── sub_<substrate_id>_{albedo,normal,roughness}.png
└── HDRI/
    └── desk_window_2k.hdr
```

---

## 7. P3 阶段最小里程碑 Checklist

- [ ] **叶片（3 种）**：`fittonia_albivenis`（网纹草）、`adiantum_raddianum`（铁线蕨）、`leucobryum_glaucum`（白发藓）双面扫描 + 图集与 `atlas_meta.json` 导出
- [ ] **扫描物件（5 个）**：`prop_stone_01`、`prop_driftwood_01`、`prop_desk_surface`、`prop_book_stack`、`prop_desk_lamp`（均减面至 ≤ 20k 三角形并验证 SceneKit 加载）
- [ ] **玻璃瓶（1 个起步，目标 3 个）**：`bottle_cylinder.usdz` + `bottle_cylinder_volume.json`（双层壁、含冷凝 UV）
- [ ] **环境贴图与基质**：1 张书桌 HDRI + 至少 3 种核心基质无缝贴图（泥炭、赤玉土、河沙）
