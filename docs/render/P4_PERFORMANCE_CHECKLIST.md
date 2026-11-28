# P4 SceneKit + Metal 渲染性能调优与 Instruments 检查清单

> 目标指标：iPhone 12 上单瓶稳定 **60 fps**，桌面 3 瓶同屏 **≥ 45 fps**。

## 1. 已实施的性能保障机制
1. **零逐帧重建几何（增量池化）**：
   - `EBPlantNode` 在初始化时预分配固定数量茎节与叶片池（`kEBMaxPooledLeaves = 28`），帧更新仅切换 `hidden`、更新 `scale`/`eulerAngles` 与着色器 Uniform，消除主线程顶点缓冲分配。
2. **Metal Compute 降频调度**：
   - `EBMoldTextureGenerator` 仅在 `maxMoldCoverage > 0.02` 时启动 Gray-Scott 反应扩散计算，并将刷新频率限制在 `10 Hz`（每帧无霉菌瓶零 GPU 算力开销）。
3. **双层玻璃与透明排序**：
   - 玻璃节点设置 `renderingOrder = 20`、`writesToDepthBuffer = NO`、`castsShadow = NO`，避免透明几何体触发无效阴影贴图渲染。
4. **单向无锁状态插值**：
   - 模拟内核在后台串行队列产出不可变 `EBBottleSnapshot`；主线程 `SCNSceneRendererDelegate` 仅执行轻量纯数学插值（`EBVisualMapper`），无互斥锁竞争。

## 2. Xcode Instruments 检查清单（真机必测项）
- [ ] **Metal System Trace**：确认单瓶 GPU 帧耗时 `< 8.0 ms`（留足 16.67 ms 预算余量），多瓶同屏 `< 16.0 ms`。
- [ ] **SceneKit Statistics HUD (`showsStatistics = YES`)**：
  - Draw Calls：单瓶 ≤ `45`（开启植物叶/茎实例化后可压至 ≤ `25`）；多瓶同屏 ≤ `120`。
  - 多边形数量：单个双层玻璃瓶 + 土壤 + 植物总三角形数 ≤ `25,000`；叠加扫描道具后单场景 ≤ `85,000`。
- [ ] **Core Animation / Time Profiler**：主线程 `renderer:updateAtTime:` 占用 `< 1.5 ms/帧`，无同步 `glFinish`/阻塞读回（真机上可直接将 `MTLTexture` 绑定给 `material.diffuse.contents` 替代 `getBytes:` CPU 回读）。
- [ ] **Energy Log（能耗与发热）**：
  - 静止观察状态或非活跃桌面页降帧至 `preferredFramesPerSecond = 30`；
  - 退入后台立即暂停 `CADisplayLink` 与 `SCNView.playing = NO`。
