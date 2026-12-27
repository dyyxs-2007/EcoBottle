# EcoBottle UI 与 3D 视觉打磨方案

**设计风格**：清晨窗边自然日光 / MUJI 植物标本画册风（Style A）
**核心原则**：克制的编辑感衬线排版、统一收敛的材质与圆角体系、柔和无噪点的自然光影、零干扰的标本观察构图。

## 全局设计 Token 收敛目标

| 维度 | Token 名称 | 值 | 适用场景 |
| --- | --- | --- | --- |
| 表面（Surface） | `surfaceBase` | `#F4F0E8` | 页面暖亚麻底纸背景、图标内衬底 |
| 表面（Surface） | `surfaceRaised` | `#FCFBF8` | 浮层毛玻璃卡片、标本主卡、主绘图区、提醒卡 |
| 表面（Surface） | `surfaceSunken` | `#EFEAE0` | 卡片内部数据区块、手账便签、物种小标签（无边框） |
| 圆角（Radius） | `radiusSmall` | `8pt` | 小标签、角标、提示胶囊 |
| 圆角（Radius） | `radiusMedium` | `12pt` | 按钮、内部凹陷块、手账便签、提示条 |
| 圆角（Radius） | `radiusLarge` | `20pt` | 浮层卡片、观察抽屉、标本板、列表主卡 |
| 主按钮色 | `mossButtonFill` | `#366346` | 实心主操作按钮（去彩色投影、高度 `46pt`） |
| 强调色 | `mossAccent` | `#2C553A` | 状态点、小字号文本、植物矢量图标 |

---

## I. 视觉第一眼冲击力与构图（#1 – #4）

### #1 修复 CJK 衬线字体回退混排
- **问题描述**：使用日文字体 `HiraMinProN-W6` / `W3` 渲染简体中文标题时，部分汉字（如 态、实、验、观、标、图、鉴、稳、氧）缺字并静默回退到默认黑体，导致同一行标题出现衬线/无衬线混排。
- **根因**：`HiraginoMincho` 字库按 JIS 标准收录字符，未完整覆盖常用简体中文字符。
- **解决方案**：在 `EBLabTheme.m` 中优先尝试原生简体宋体 `STSongti-SC-Bold` / `STSongti-SC-Regular`；若运行环境未安装该字库，直接统一回退到全套 `PingFangSC-Semibold` / `PingFangSC-Regular`，彻底杜绝单行混排。
- **涉及文件**：`App/EcoBottle/Modules/Common/EBLabTheme.m`
- **状态**：- [x] 已完成

### #2 消除桌面与背景的硬地平线分割线
- **问题描述**：实验桌画面约 27% 高度处存在一条笔直锐利的地平线切线，将木纹桌面与背景罩生硬割裂，破坏静物棚拍感。
- **根因**：桌面圆柱边缘与背景穹顶直接相接，形成锐利几何边界。
- **解决方案**：在 `EBBottleSceneBuilder.mm` 中将桌面改为 `5.20m` 平面并挂载径向 Alpha 渐隐遮罩纹理（中心清晰、外缘平滑羽化淡出至 `#E0DAD0` 背景色），同时保持全局 `fogStartDistance = 0.0` 不冲淡玻璃瓶通透度。
- **涉及文件**：`App/EcoBottle/Render/EBBottleSceneBuilder.mm`
- **状态**：- [x] 已完成

### #3 优化实验桌瓶身垂直居中与主体占比
- **问题描述**：实验桌视图顶部胶囊与瓶盖之间留白过大，而瓶底紧贴底部浮层卡片，且瓶身整体偏小。
- **根因**：桌面相机 `defaultDistance = 0.78f` 偏远且未按上下 UI 走廊做垂直取景偏移。
- **解决方案**：调整桌面相机默认距离至 `0.66f`、俯角 `0.26f`，并设置垂直取景偏移 `verticalFramingOffset = -0.038f`，将生态瓶稳稳居中于顶部区域胶囊与底部卡片之间的视觉走廊。
- **涉及文件**：`App/EcoBottle/Modules/Desk/EBDeskViewController.m`
- **状态**：- [x] 已完成

### #4 改善玻璃瓶金属卡扣材质质感
- **问题描述**：密封卡扣钢丝漫反射过白，在明亮棚拍光线下泛白失真，缺乏不锈钢金属感。
- **根因**：`steelMat` 的 `diffuse` 设置为 `(0.91, 0.92, 0.94)` 过亮且 `metalness` 偏保守。
- **解决方案**：将 `steelMat` 调整为哑光拉丝不锈钢参数：`diffuse = RGB(0.54, 0.56, 0.59)`、`metalness = 0.82`、`roughness = 0.30`，让折弯处捕捉细腻真实的金属高光。
- **涉及文件**：`App/EcoBottle/Render/EBBottleSceneBuilder.mm`
- **状态**：- [x] 已完成

---

## II. 信息层级与排版打磨（#5 – #10）

### #5 优化实验桌底部卡片指标层级与留白
- **问题描述**：指标数值 `17.5pt Semibold` 喧宾夺主抢走瓶名视觉焦点；“氧气 O2”混写名称与单位；竖向分割线制造视觉碎感。
- **根因**：数值与单位同字号同字重，且使用多余分割线切分三列。
- **解决方案**：新增 `+attributedMetricValue:unit:valueSize:weight:color:` 统一排版数字与弱化单位（`62%` 字号 + `inkMuted`），简化列标题为“氧气 / 湿度 / 温度”，移除三列之间的竖向分割线。
- **涉及文件**：`App/EcoBottle/Modules/Common/EBLabTheme.{h,m}`、`App/EcoBottle/Modules/Desk/EBDeskViewController.m`
- **状态**：- [x] 已完成

### #6 将状态胶囊整合进实验桌副标题行
- **问题描述**：右上角“稳态中”状态胶囊与左侧衬线大标题对齐显挤，且占用标题行横向空间。
- **根因**：标题与状态胶囊共占第一行。
- **解决方案**：第一行只保留生态瓶大标题；第二行用 `6×6pt` 彩色状态圆点 + 状态文本 + `· 第 %.1f 天 · 区域` 左对齐展示，视觉更舒展。
- **涉及文件**：`App/EcoBottle/Modules/Desk/EBDeskViewController.m`
- **状态**：- [x] 已完成

### #7 将语义模糊的 `+` 方块按钮改为明确“新建”按钮
- **问题描述**：实验桌主按钮旁的纯白 `+` 方框语义不明确（容易误解为加水或添植物），视觉块面也偏重。
- **根因**：仅用无文字的 `plus` 图标按钮且固定 48pt 方框。
- **解决方案**：将右侧次按钮改为带明确图标与标签的轻量次级按钮 `+ 新建`，保留左侧“进入观察”为主操作焦点。
- **涉及文件**：`App/EcoBottle/Modules/Desk/EBDeskViewController.m`
- **状态**：- [x] 已完成

### #8 柔和化主操作按钮视觉重量并去除绿色投影
- **问题描述**：`#2C553A` 主按钮在浅色浮层卡上显得过重，且自带绿色投影污染下方毛玻璃透色。
- **根因**：深松绿大面积色块配高饱和投影过沉。
- **解决方案**：主按钮填充提亮约 10% 至 `mossButtonFill`（`#366346`），高度微降至 `46pt`，彻底移除彩色投影（`shadowOpacity = 0`）。
- **涉及文件**：`App/EcoBottle/Modules/Common/EBLabTheme.{h,m}`
- **状态**：- [x] 已完成

### #9 梳理观察页抽屉双行头部层级
- **问题描述**：观察页抽屉头部同时塞入长标题、天数、状态胶囊与“详情^”按钮，窄屏易截断。
- **根因**：所有元信息挤在单行水平栈内。
- **解决方案**：重构为简洁双行头部：第一行仅显示生态瓶名称，右侧为纯图标 `44×44pt` 展开/收起按钮；第二行显示状态圆点 + 状态词 + `· 第 %.1f 天`。同步优化指标文案（“CO₂”、“氧气”、“湿度”、“温度”、“霉菌”）与数值单位弱化排版。
- **涉及文件**：`App/EcoBottle/Modules/Detail/EBBottleDetailViewController.m`
- **状态**：- [x] 已完成

### #10 规范倍速控件排版、支持暂停与速率说明
- **问题描述**：倍速分段使用英文字母 `x`（`1x`），缺少“暂停”档位，且用户不易直观换算模拟流逝速度。
- **根因**：分段文本及 `syncDrawerFromViewModel` 未映射 `0.0` 档位，缺乏下方辅助说明。
- **解决方案**：分段更新为 `@[@"暂停", @"1×", @"24×", @"120×", @"1000×"]`（使用标准乘号 `×`），接入 `0.0` 暂停支持，并在分段下方加一行静谧速率提示（如 `标准观察 · 1 小时 ≈ 1 天`）。
- **涉及文件**：`App/EcoBottle/Modules/Detail/EBBottleDetailViewController.m`
- **状态**：- [x] 已完成

---

## III. 设计系统收敛（#11 – #14）

### #11 圆角尺度收敛为 3 档语义 Token
- **问题描述**：全项目散落近 10 种零碎圆角值（8 / 10 / 11 / 12 / 14 / 15 / 16 / 18 / 20 / 22 / 24）。
- **根因**：各控制器手写硬编码圆角。
- **解决方案**：在 `EBLabTheme` 统一定义 `radiusSmall (8)`、`radiusMedium (12)`、`radiusLarge (20)` 并在全 App 替换收敛。
- **涉及文件**：`EBLabTheme.{h,m}` 及各模块 VC
- **状态**：- [x] 已完成

### #12 浅白表面色收敛为 3 档语义 Token
- **问题描述**：代码中分散着多种近似米白硬编码 `colorWithRed:...`，缺乏明晰的层级对比。
- **根因**：缺少统一的表面层次命名。
- **解决方案**：在 `EBLabTheme` 定义 `surfaceBase (#F4F0E8)`、`surfaceRaised (#FCFBF8)`、`surfaceSunken (#EFEAE0)` 并全面替换硬编码米白色。
- **涉及文件**：`EBLabTheme.{h,m}`、各模块 VC 与 `EBLabStickyNoteView.m`
- **状态**：- [x] 已完成

### #13 消除“卡中套卡”的多重边框嵌套
- **问题描述**：标本架、图鉴、尸检、孪生实验及造瓶页存在外卡套内卡的双层细边框与重复阴影。
- **根因**：内层分组块也统一套用了描边卡片样式。
- **解决方案**：每屏只保留一层浮起表面（`surfaceRaised` + 轻描边/阴影），内部信息分组改为无边框的 `surfaceSunken` 凹陷底色或纯留白。
- **涉及文件**：`EBBottleDetailViewController.m`、`EBShelfViewController.m`、`EBCodexViewController.m`、`EBAutopsyViewController.m`、`EBTwinBottleViewController.m`、`EBCreationViewController.m`、`EBLabStickyNoteView.m`
- **状态**：- [x] 已完成

### #14 收敛过度泛滥的胶囊（Pill）样式
- **问题描述**：状态、分类、库存、日志角标、提示条大量堆砌圆角胶囊边框，削弱视觉重点。
- **根因**：被动展示类信息也复用了交互胶囊样式。
- **解决方案**：胶囊样式仅保留给主状态徽章与交互过滤器；图鉴分类/插穗数、观察笔记天数据徽章、尸检报告标头改用轻量纯文字+图标对齐排版。
- **涉及文件**：`EBCodexViewController.m`、`EBJournalViewController.m`、`EBAutopsyViewController.m`
- **状态**：- [x] 已完成

---

## IV. 3D 植物与底床细节打磨（#15 – #17）

### #15 调整网纹草（Fittonia）与冷水花（Pilea）为低矮饱满丛生形态
- **问题描述**：两种观叶草目前主茎过高且叶片偏顶生，观感像迷你棕榈树而非低矮饱满的丛生灌丛。
- **根因**：沿用通用 `EBPlantGrowthRosette` 高度分布（`0.14..0.94`）和较高茎限。
- **解决方案**：在 `EBPlantGeometry.m` 为 `speciesCode 0/1` 单独收敛茎高上限至 `<= 0.024m`，叶片从底部密集起生并按黄金角逐层外展，形成贴土饱满的莲座丛冠。
- **涉及文件**：`App/EcoBottle/Render/EBPlantGeometry.m`
- **状态**：- [x] 已完成

### #16 消除土壤剖面的机械平切感与均匀“巧克力蛋糕”质感
- **问题描述**：腐殖土侧面纹理均匀、顶缘近乎机械水平线，贴近玻璃壁处缺乏真实堆填起伏和自然层理。
- **根因**：腐殖土侧壁顶部闭合线固定平切（`waveTop:NO`），纹理缺少水平沉降层理与壁面毛细暗化。
- **解决方案**：开启腐殖土顶缘有机起伏 `waveTop:YES` 并与顶面边缘网格精确数学无缝对齐；在 `EBProceduralTextures.m` 为腐殖土加入微妙水平沉降纹理波动；在 `EBShaderModifiers.m` 增强潮湿土壤贴壁暗化。
- **涉及文件**：`EBSoilAndMossNode.mm`、`EBProceduralTextures.m`、`EBShaderModifiers.m`
- **状态**：- [x] 已完成

### #17 强化苔藓立体绒垫感与造景石圆润自然感
- **问题描述**：苔藓垫偏扁平、直立配子体绒毛稀疏；造景青龙石棱角过于生硬尖锐。
- **根因**：苔藓穹顶系数偏低（`0.28f`）且直立丝偏少；造景石复用低面数硬面岩函数 `EBAppendFacetedRock`。
- **解决方案**：提升苔藓穹顶饱满度至 `0.40f` 并增加 50% 细绒叶片密度（每丛 54 簇，共 486 簇批处理）；将 2 块主造景石改由平滑曲面石生成器 `EBAppendOrganicVolcanicStone` 构造，赋湿润板岩法线与中等微湿光泽（`roughness = 0.54`）。
- **涉及文件**：`App/EcoBottle/Render/EBSoilAndMossNode.mm`
- **状态**：- [x] 已完成

---

## V. 动效、触感与平台规范（#18 – #20）

### #18 为实验桌切换瓶位增加平滑视觉过渡与触感反馈
- **问题描述**：切换实验桌 1–5 号槽位时 3D 瓶瞬间跳变，缺乏空间连续感。
- **根因**：重建模版后直接替换节点，未加入轻量动画和触感。
- **解决方案**：引入 `UISelectionFeedbackGenerator` 轻触反馈，切换时在非 Reduce Motion 下对 `_bottleRootNode` 执行 `0.24s` 柔和透明度+缩放+轻位移交叉过渡。
- **涉及文件**：`App/EcoBottle/Modules/Desk/EBDeskViewController.m`
- **状态**：- [x] 已完成

### #19 柔化观察页顶部临界预警横幅
- **问题描述**：全宽刺眼锈红横幅配白字在素雅画册界面中过于突兀。
- **根因**：整块深锈红填充破坏整体色调协调。
- **解决方案**：改为植物学提示条样式：`surfaceRaised` 浅色底 + `0.5pt hairline` 细边 + 左侧 `3pt` `rustDanger` 竖向指示条 + 深色正文文本。
- **涉及文件**：`App/EcoBottle/Modules/Detail/EBBottleDetailViewController.m`
- **状态**：- [x] 已完成

### #20 强制浅色界面模式并接入动态字体基础支持
- **问题描述**：系统处于深色模式时，导航栏、弹窗、控件等系统组件可能透出深色边框或文本；正文未响应系统动态字体缩放。
- **根因**：窗口未显式锁定 `UIUserInterfaceStyleLight`，正文方法未使用 `UIFontMetrics`。
- **解决方案**：在 `EBAppCoordinator.m` 中固定 `_window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;`；在 `EBLabTheme.m` 通过 `UIFontMetrics` 封装 `bodyFontOfSize:` 与 `bodyMediumFontOfSize:`（限制合理上限防止卡片撑爆）。
- **涉及文件**：`App/EcoBottle/App/EBAppCoordinator.m`、`App/EcoBottle/Modules/Common/EBLabTheme.m`
- **状态**：- [x] 已完成

---

## 验证清单
- [x] `make -C EcoCore test` 全部通过（6/6）
- [x] iOS 设备全量编译 `** BUILD SUCCEEDED **`
- [x] Xcode XCTest 全量通过（18/18）
- [x] 模拟器显式编译安装截图，肉眼核验桌面主视角、瓶内植物/土壤/卡扣细节及底部卡片质感
