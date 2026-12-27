# EcoBottle · 生态瓶

> 一款基于 **纯 C11 质量守恒微生态仿真内核** 与 **SceneKit + Metal 实时渲染** 的 iOS 3D 密闭生态瓶模拟应用。  
> 在虚拟的温室原木实验桌上亲手配置玻璃瓶型、分层基质、植物群落与微型食物网，观察密闭生态在昼夜光热、碳氧水循环与捕食关系下的长期演化与兴衰。

![Platform](https://img.shields.io/badge/Platform-iOS%2016.0%2B-2F5D46?style=flat-square)
![Language](https://img.shields.io/badge/Language-Objective--C%20%7C%20C%2B%2B17%20%7C%20C11-575046?style=flat-square)
![Render](https://img.shields.io/badge/Graphics-SceneKit%20%2B%20Metal-3E6B52?style=flat-square)
![Storage](https://img.shields.io/badge/Storage-SQLite%20WAL-7A6F5D?style=flat-square)

---

## 实景预览

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/desk_live.jpg" alt="生态实验桌实机界面" width="260" /><br />
      <sub><b>生态实验桌</b> · 雨林窗景与 5 光区槽位</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/creation_studio.jpg" alt="四步造瓶工坊" width="260" /><br />
      <sub><b>造瓶工坊</b> · 6 种瓶型与拖拽底床剖面</sub>
    </td>
    <td align="center" width="34%">
      <img src="docs/screenshots/conservatory_wide.jpg" alt="3D 温室全景" width="300" /><br />
      <sub><b>温室场景</b> · 靠窗原木桌、下层收纳与 3D 室内绿植</sub>
    </td>
  </tr>
</table>

---

## 核心特性

### 1. 纯 C11 确定性微生态内核（`EcoCore`）
- **质量守恒闭环**：对瓶内 **碳（C）、氧（O₂）、水（H₂O）** 进行严格守恒校验，内置跨步长与随机配置守恒回归测试。
- **三维底床与多过程耦合**：基于 `8 × 8 × 3` 空间网格（上层基质 / 下层基质 / 排水层），耦合模拟光合-光竞争、植物呼吸与器官碳分配、蒸腾与内壁凝露、好氧/厌氧分解、毒素累积、霉菌扩散与微气候波动。
- **确定性与离线追赶**：自带确定性 PRNG 与版本化二进制状态序列化（ABI v2），支持高倍速快进、后台离线演化追赶以及双瓶 A/B 严格复现实验。

### 2. 真实物种体系与微型食物网
- **6 种玻璃容器**：球形瓶、广口卡扣罐、水滴窄口瓶、药房钟罩瓶、锥形烧瓶、六棱几何瓶，每种瓶型拥有真实的口径、容积与几何截面。
- **分层底床与 6 种基质**：支持拖拽剖面或精确滑块调节 **排水层（陶粒/砾石）+ 隔离层（无纺布/水苔）+ 活性炭净水层 + 种植基质** 厚度，自由混配泥炭土、椰糠、赤玉土、腐叶土、河沙、林下土。
- **14 种真实植物**：网纹草、冷水花、卷柏、铁线蕨、袖珍椰子、小叶薜荔、白发藓、大灰藓、拟石莲多肉、罗勒、宝石兰、西瓜皮椒草、积水小凤梨、迷你菖蒲，各具独立光补偿/饱和点、温湿耐受、冠层高度与水涝/干旱阈值。
- **4 种微型动物与捕食平衡**：
  - **跳虫**（*Collembola*）：啃食霉菌与微碎屑，抑制霉变爆发
  - **白鼠妇**（*Trichorhina tomentosa*）：分解枯落物并促进底质翻动
  - **迷你琥珀蜗牛**（*Succinea putris*）：植食性消费活体嫩叶，过度繁殖会啃毁植被
  - **热带拟蝎**（*Chelifer* sp.）：微型捕食者，压制过剩节肢/幼体种群以维持食物网平衡

### 3. SceneKit + Metal 实时渲染与温室造景
- **物理光学玻璃与动态材质**：自定义 Metal Shader Modifiers 模拟清透瓶身折射、Fresnel 边缘高光与内壁冷凝雾滴；基于 Gray-Scott 反应扩散方程动态生成有机霉斑贴图。
- **四光区实景温室环境**：围绕靠窗紧凑原木工作台构建温室场景，窗外搭载摄影级热带雨林溪流实景，并随 **窗边散射 / 窗边直射 / 植物补光灯 / 室内阴凉** 四个光区自动切换光色氛围；室内配有大尺度 3D 龟背竹、袖珍椰子、波士顿蕨、西瓜皮椒草、吊盆绿萝与桌下收纳层架。
- **流畅相机与零闪屏优化**：支持 360° 轨道环绕与放大镜微距景深模式；状态缓存与昼夜光照时间平滑阻尼彻底消除高倍速推演及切槽时的频闪问题。

### 4. 完整观察与研究玩法闭环
- **生态实验桌（Desk）**：5 个独立光区桌位，支持在真实环境光照下同时培育多只生态瓶。
- **四步造瓶工坊（Creation）**：内置快捷生态预设、可视化分层剖面、瓶内植物拖拽摆位、可折叠 6 轴生态预测雷达图与一键扩大 3D 预览。
- **深度观察与养护（Detail）**：支持「纯密闭挑战」或开盖换气、微雾补水、清腐修剪、移位调光、补投微动物、分株采穗驯化等操作；提供实时 O₂ / CO₂ / 湿度 / 温度与主控通量监测。
- **研究档案系统**：包含 **标本架（Shelf）**、**物种图鉴（Codex）**、**观察笔记（Journal）**、**实验课题（Contracts）**、**双瓶对照实验（Twin）** 与崩溃后的 **生态尸检报告（Autopsy）**。
- **分享与导出**：支持生态瓶配方码与二维码分享、实物造瓶复刻清单生成、延时摄影视频导出（AVFoundation）与温室环境声景。
- **统一视觉语言与弹窗体系**：全 App 采用植物志暖亚麻纸感视觉系统，并通过完全解耦的 `EBLabDialogController` 统一替代所有系统弹窗（Alert / ActionSheet / 自定义内容槽）。

---

## 系统架构

```mermaid
flowchart TB
    subgraph UI["App Modules (Objective-C · MVVM + UIKit)"]
        Desk["Desk 实验桌"]
        Creation["Creation 造瓶工坊"]
        Detail["Detail 观察与养护"]
        Archive["Shelf 标本架 / Codex 图鉴 / Journal 笔记"]
        Lab["Twin 双瓶对照 / Autopsy 尸检 / Contracts 课题"]
        Theme["EBLabTheme & EBLabDialogController 统一视觉与弹窗"]
    end

    subgraph Render["3D Render Pipeline (SceneKit + Metal)"]
        SceneBuilder["EBBottleSceneBuilder 温室与瓶体组装"]
        Camera["EBBottleCameraController 轨道与微距景深"]
        Geo["EBPlantGeometry & EBSoilAndMossNode 程序化植物/底床"]
        Shaders["Metal Shaders (玻璃折射 / 凝露 / Gray-Scott 霉斑)"]
    end

    subgraph Services["Domain · Data · Services"]
        Store["EBBottleStore & EBSQLiteBottleRepository (SQLite WAL)"]
        Clock["EBClockService 离线追赶与倍速时钟"]
        Extras["Narrator / Autopsy / RecipeQR / Timelapse / Audio"]
    end

    subgraph Core["EcoCore (纯 C11 确定性仿真内核)"]
        World["eco_world · eco_light · eco_air · eco_soil"]
        Bio["eco_plant · eco_fauna · eco_mold · eco_events"]
        Check["eco_conservation 碳/氧/水质量守恒校验"]
    end

    subgraph Tools["tools/tuner (Python 离线校准工具链)"]
        Calib["Sobol 敏感性分析 · Optuna 校准 · 分岔对照"]
    end

    UI --> Render
    UI --> Services
    Services -->|"ObjC++ Bridge (EBSimulationEngine.mm)"| Core
    Tools -.->|"ctypes 调用 libecocore.dylib"| Core
```

---

## 目录结构

```text
EcoBottle/
├── EcoCore/                       # 独立纯 C11 生态仿真内核（零 iOS 依赖）
│   ├── include/eco_core.h         # 稳定扁平 POD ABI 与数据结构定义
│   ├── src/                       # 世界步进、光热、气液、土壤、植物、动物、霉菌、守恒校验
│   ├── data/                      # 14 种植物 + 4 种动物 + 6 种基质 JSON 参数及 Schema
│   ├── tests/test_ecocore.c       # 确定性、质量守恒、序列化与边界事件单元测试
│   ├── Makefile & CMakeLists.txt
├── App/                           # iOS 原生工程（Objective-C / ObjC++）
│   ├── project.yml                # XcodeGen 工程声明（iOS 16.0+）
│   ├── EcoBottle.xcodeproj
│   ├── EcoBottle/
│   │   ├── App/                   # 应用入口、SceneDelegate 与协调器
│   │   ├── Bridge/                # EBSimulationEngine.mm（C11 内核桥接）
│   │   ├── Domain/                # 不可变领域模型与协议隔离层
│   │   ├── Data/                  # SQLite WAL 持久化、数据库迁移与物种仓
│   │   ├── Services/              # 调度时钟、叙事、尸检、成就、二维码、延时摄影、音效
│   │   ├── Render/                # SceneKit 场景、相机、植物/基质几何、Metal Shaders
│   │   └── Modules/               # Desk / Creation / Detail / Shelf / Codex / Journal / Twin / Autopsy / Common
│   └── EcoBottleTests/            # 核心模拟、持久化、全流程、渲染防遮挡与 UI 回归测试
├── tools/
│   ├── tuner/                     # Python 仿真封装、Sobol 敏感性分析、Optuna 参数校准脚本
│   └── asset_pipeline/            # Blender / 叶片扫描 / 贴图验证离线资产管线
└── docs/
    ├── design/                    # GDD、物种参数手册、3D 写实路线图、UI 打磨方案
    ├── render/                    # 渲染性能核查清单
    ├── asset_pipeline/            # 资产管线手册
    └── screenshots/               # README 实机预览图
```

---

## 构建与测试

### 环境要求
- macOS + Xcode 15 及以上（支持 iOS 16.0+ SDK）
- `clang` / `make`（运行纯 C11 `EcoCore` 测试）
- 可选：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（仅在修改 `App/project.yml` 后重新生成工程时需要）
- 可选：Python 3（用于运行 `tools/tuner/` 参数校准脚本）

### 1. 运行纯 C11 核心引擎测试（6 项）
```bash
make -C EcoCore test
```
验证 ABI 结构体尺寸、10,000 步确定性一致、20 组随机配置碳/氧/水质量守恒、二进制序列化往返以及生态事件边界条件。

### 2. 运行 iOS 应用全量单元与渲染回归测试（23 项）
```bash
xcodebuild \
  -project App/EcoBottle.xcodeproj \
  -scheme EcoBottle \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  test
```

### 3. 编译真机架构（`arm64`）
```bash
xcodebuild \
  -project App/EcoBottle.xcodeproj \
  -scheme EcoBottle \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

### 4. 在 Xcode 中打开运行
```bash
open App/EcoBottle.xcodeproj
```
选择 `EcoBottle` Scheme 与目标 iPhone 模拟器或真机即可直接运行。

---

## 延伸文档

- [游戏与系统设计文档（GDD）](docs/design/GDD.md)
- [物种生理参数参考手册](docs/design/species_reference.md)
- [3D 写实演进路线图](docs/design/realism_3d_roadmap.md)
- [渲染性能核查清单](docs/render/P4_PERFORMANCE_CHECKLIST.md)
- [离线资产管线说明](docs/asset_pipeline/ASSET_PIPELINE_MANUAL.md)
