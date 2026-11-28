# EcoBottle iOS App (P2 工程骨架)

## 架构说明
- **语言与前缀**：Objective-C（类前缀 `EB`）+ ObjC++ 桥接（`EBSimulationEngine.mm`）+ C11 模拟内核（直接编译 `../EcoCore/src/*.c`，零修改）。
- **协议隔离**：`Domain/Protocols/` 定义 `EBSimulationEngineProtocol`、`EBBottleRepositoryProtocol`、`EBClockProtocol`，所有上层服务与 ViewController 仅依赖不可变 Domain 模型与协议。
- **持久化**：默认通过内置 `libsqlite3.tbd`（WAL 模式 + `PRAGMA user_version` 版本迁移 `EBDatabaseMigrator`）实现 `EBSQLiteBottleRepository`，后续如需切换至腾讯 WCDB 或引入 Masonry 布局，只需替换对应实现类与布局层，无需改动 Domain/Bridge/Services。

## 构建与测试
```bash
cd App
xcodegen generate
xcodebuild test -project EcoBottle.xcodeproj -scheme EcoBottle -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```
