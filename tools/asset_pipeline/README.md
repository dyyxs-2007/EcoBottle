# EcoBottle P3 真实素材管线工具集

详细操作手册见 [ASSET_PIPELINE_MANUAL.md](../../docs/asset_pipeline/ASSET_PIPELINE_MANUAL.md)。

## 目录结构
- `object_capture_cli/`：macOS Swift CLI（`PhotogrammetrySession` 批量重建 `.usdz`）
- `blender/`：`process_scan.py`（扫描减面与法线烘焙）、`generate_bottles.py`（双层壁玻璃瓶与容积导出）、`bottle_profiles.py`（纯 Python 轮廓与容积解析模块）
- `leaf_scanner/`：`process_leaves.py`（平板扫描漫反射+背光透光抠图、法线与图集打包）
- `textures/`：`make_seamless.py`（微距土壤/苔藓去光照、无缝平铺与法线提取）

## 一键校验命令
```bash
cd tools/asset_pipeline/object_capture_cli && swift build
cd ../../..
python3 -m py_compile tools/asset_pipeline/blender/process_scan.py tools/asset_pipeline/blender/generate_bottles.py
.venv/bin/python -m unittest discover -s tools/asset_pipeline/blender -p 'test_*.py' -v
.venv/bin/python -m unittest discover -s tools/asset_pipeline/leaf_scanner -p 'test_*.py' -v
.venv/bin/python -m unittest discover -s tools/asset_pipeline/textures -p 'test_*.py' -v
```
