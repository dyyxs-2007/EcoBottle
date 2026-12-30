# EcoBottle · 生态瓶

> 一款 iOS 3D 密闭生态瓶模拟应用，使用 **C11** 编写生态仿真核心，并由 **SceneKit + Metal** 负责实时渲染。  
> 在温室实验桌上挑选玻璃瓶、铺设基质、配置植物与微型生物，观察它们在光照和水气循环下的长期变化。

![Platform](https://img.shields.io/badge/Platform-iOS%2016.0%2B-2F5D46?style=flat-square)
![Language](https://img.shields.io/badge/Language-Objective--C%20%7C%20C%2B%2B17%20%7C%20C11-575046?style=flat-square)
![Render](https://img.shields.io/badge/Graphics-SceneKit%20%2B%20Metal-3E6B52?style=flat-square)
![Storage](https://img.shields.io/badge/Storage-SQLite-7A6F5D?style=flat-square)

---

## 实景预览

<p align="center">
  <img src="docs/screenshots/bottle_macro.jpg" alt="EcoBottle 生态瓶微距观察实机截图" width="360" /><br />
  <sub><b>微距观察实机界面</b> · 瓶内植物苔藓群落与实时环境监测面板</sub>
</p>

---

## 主要特性

### 1. 生态仿真核心（`EcoCore`）
- 独立的纯 C11 引擎，模拟瓶内的碳、氧、水循环，以及光照、湿度、植物生长、分解与霉变过程，并附带质量守恒回归测试。
- 仿真过程支持存档序列化、倍速快进、离线演化追赶以及双瓶对照复现。

### 2. 容器、植物与微型生物
- **6 种玻璃容器**：球形瓶、卡扣罐、水滴瓶、钟罩瓶、锥形烧瓶、六棱瓶，各自对应不同的口径与容积。
- **分层底床与 6 种基质**：可自由调节排水层、隔离层、活性炭层和种植基质的厚度与配比。
- **14 种植物与 4 种微型生物**：涵盖多种热带观叶植物与苔藓，搭配跳虫、白鼠妇、蜗牛与拟蝎，在瓶内构成相互制约的小型食物网。

### 3. 3D 温室与渲染
- 使用 SceneKit 与 Metal 呈现透明玻璃质感、内壁凝露、植物造型与动态霉斑效果。
- 提供 4 种不同光照氛围的温室桌面环境，支持 360° 环绕查看与微距观察。

### 4. 造瓶、养护与档案系统
- **核心流程**：在实验桌（Desk）管理多只生态瓶，通过造瓶工坊（Creation）搭建新瓶，在详情页（Detail）进行纯密闭挑战或开盖换气、补水、修剪等养护操作。
- **观察与记录**：提供标本架、物种图鉴、观察笔记、实验课题、双瓶对照以及崩溃后的尸检报告。
- **分享与导出**：支持配方二维码分享、延时摄影视频导出和环境音效。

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
    end

    subgraph Render["3D Render Pipeline (SceneKit + Metal)"]
        SceneBuilder["场景与瓶体组装"]
        Camera["轨道与微距相机"]
        Geo["植物与底床模型"]
        Shaders["Metal Shaders (玻璃 / 凝露 / 霉斑)"]
    end

    subgraph Services["Domain · Data · Services"]
        Store["SQLite 存储与仓库层"]
        Clock["离线追赶与倍速时钟"]
        Extras["叙事 / 尸检 / 二维码 / 延时摄影 / 音效"]
    end

    subgraph Core["EcoCore (纯 C11 仿真核心)"]
        World["光照 · 空气 · 土壤 · 世界步进"]
        Bio["植物 · 微动物 · 霉菌 · 事件"]
        Check["碳 / 氧 / 水质量守恒校验"]
    end

    subgraph Tools["tools/tuner (Python 离线校准)"]
        Calib["参数敏感性分析与校准脚本"]
    end

    UI --> Render
    UI --> Services
    Services -->|"ObjC++ Bridge"| Core
    Tools -.->|"ctypes"| Core
```

---

## 目录结构

```text
EcoBottle/
├── EcoCore/                       # 独立纯 C11 生态仿真核心（无 iOS 依赖）
│   ├── include/eco_core.h         # 核心数据结构与对外接口
│   ├── src/                       # 步进、光热、气液、土壤、生物与守恒校验
│   ├── data/                      # 物种与基质参数配置
│   ├── tests/test_ecocore.c       # 内核单元测试
│   └── Makefile & CMakeLists.txt
├── App/                           # iOS 原生工程（Objective-C / ObjC++）
│   ├── project.yml                # XcodeGen 工程配置（iOS 16.0+）
│   ├── EcoBottle.xcodeproj
│   ├── EcoBottle/
│   │   ├── App/                   # 应用入口与路由协调
│   │   ├── Bridge/                # C11 内核 ObjC++ 桥接
│   │   ├── Domain/                # 领域模型与协议
│   │   ├── Data/                  # SQLite 存储与物种数据
│   │   ├── Services/              # 时钟、叙事、尸检、二维码、延时摄影、音效
│   │   ├── Render/                # SceneKit 场景、相机、模型与 Metal Shaders
│   │   └── Modules/               # 各业务页面与通用组件
│   └── EcoBottleTests/            # 单元、持久化与渲染回归测试
├── tools/
│   ├── tuner/                     # Python 仿真参数校准脚本
│   └── asset_pipeline/            # 离线资产与贴图处理脚本
└── docs/
    ├── design/                    # 设计文档、物种参数手册与路线图
    ├── render/                    # 渲染性能核查清单
    ├── asset_pipeline/            # 资产管线说明
    └── screenshots/               # 实机截图
```

---

## 构建与测试

### 环境要求
- macOS + Xcode 15 及以上（支持 iOS 16.0+ SDK）
- `clang` / `make`（运行纯 C11 `EcoCore` 测试）
- 可选：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（修改 `App/project.yml` 后重新生成工程）
- 可选：Python 3（运行 `tools/tuner/` 校准脚本）

### 1. 运行纯 C11 核心测试（6 项）
```bash
make -C EcoCore test
```

### 2. 运行 iOS 应用全量测试（23 项）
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

### 4. 在 Xcode 中运行
```bash
open App/EcoBottle.xcodeproj
```
选择 `EcoBottle` Scheme 与模拟器或真机即可运行。

---

## 延伸文档

- [游戏与系统设计文档（GDD）](docs/design/GDD.md)
- [物种生理参数参考手册](docs/design/species_reference.md)
- [3D 写实演进路线图](docs/design/realism_3d_roadmap.md)
- [渲染性能核查清单](docs/render/P4_PERFORMANCE_CHECKLIST.md)
- [离线资产管线说明](docs/asset_pipeline/ASSET_PIPELINE_MANUAL.md)
