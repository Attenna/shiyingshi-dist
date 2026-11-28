# 新插件仓库模板

从 `shiyingshi-dist/templates/plugin/` 复制出来的最小可用骨架：一个能跑 CI 的插件仓库。

## 复制什么

```powershell
# 在新建的插件仓库根目录执行（把路径换成你的 dist 检出位置）
Copy-Item D:\Projects\shiyingshi-dist\templates\plugin\.github -Recurse -Force .
Copy-Item D:\Projects\shiyingshi-dist\templates\plugin\_tests -Recurse -Force .
Copy-Item D:\Projects\shiyingshi-dist\templates\plugin\.gitignore -Force .
```

| 文件 | 作用 |
|---|---|
| `.github/workflows/smoke.yml` | 双 matrix（core `main` + 当期 tag）的插件冒烟：注入 `core/plugins/<id>`、跑 `_tests/*.tscn`、无头启动断言 `插件已加载并启用: <id>` |
| `_tests/test_placeholder.gd` / `.tscn` | 占位测试（校验 `plugin.json` 字段、`provides` 路径、`plugin.gd` 可加载） |
| `.gitignore` | 忽略 `.godot/`、`builds/`、`*.tmp`、`*.log` |

## 复制后必须改（checklist）

1. **`plugin.json`**（本模板不含，请从既有插件抄骨架）：
   - `id` 用 snake_case、全局唯一，且**与内核 `plugins/<id>` 目录名一致**；
   - `api_version` 写 `>=2.0.0 <3.0.0` 这类范围；`dependencies` 只写真实依赖（缺失/环依赖会被内核**阻塞不加载**）；
   - `provides.scenes/panels` 里的路径相对插件目录，`.tscn` 的 `ext_resource` 用相对路径且**不要**带 `uid=`
     （跨目录的旧 uid 会失效）。
2. **`plugin.gd`**：`extends Plugin`，实现加载/卸载逻辑；插件内其它脚本用
   `get_script().resource_path.get_base_dir().path_join(...)` 定位资源（变量要显式 `: String`）。
3. **`_tests/test_placeholder.*`**：改名成 `test_<功能>.gd` / `.tscn`，把占位断言换成真实断言；
   建议一个功能一个场景文件（CI 会跑 `_tests/*.tscn` 全部）。
4. **`.github/workflows/smoke.yml`**：把 `matrix.core_ref` 的第二项换成本插件支持的**当期 core tag**
   （`main` 保留，用于提前发现内核改动）；其余不用改（插件 id 自动从 `plugin.json` 读取）。
5. **`README.md`**：写清用途、依赖、组件参数（用户看的是这个，不是 `plugin.json` 的 description）。
6. **在交付仓库注册**：`shiyingshi-dist/manifest.json` 加一条
   `{ "id": "<id>", "repo": "https://github.com/Attenna/shiyingshi-plugin-<name>.git", "ref": "v1.0.0", "subdir": ".", "enabled": true }`，
   跑一次 `assemble.ps1 -SkipExport` 确认插件出现在 `dist/mods/<id>/`。
7. **打 tag**：发布用 `v1.0.0` 这类语义化 tag，`manifest.ref` 指向 tag 而不是分支。

## 首次 CI 验收

- 推送后 `smoke.yml` 两个矩阵格都应为绿（`core main` 与当期 tag）；
- 本地等价冒烟（插件已引导到 `<core>/plugins/<id>`）：
  ```powershell
  D:\Godot_v4.5.1-stable_mono_win64\Godot_v4.5.1-stable_mono_win64_console.exe --headless --path <core> res://plugins/<id>/_tests/test_placeholder.tscn
  ```
- 交付侧的端到端验证不在这里做：`shiyingshi-dist` 的 `plugin-bans.yml`（三铁律 grep）与
  `release.yml`（组装 + 冒烟）会将本插件纳入检查。

## 三条铁律（违反即被 dist CI 拦下）

1. 插件不引用插件：禁止 `preload`/`load` 其它插件的脚本，禁止跨插件 `get_node("../...")`；
2. 服务只从访问层获取：禁止硬编码 `/root/Kernel`，用 `PluginContext.for_node(self)` 或基类 getter；
3. 事件名 / 数据字段名常量化：事件名进 `EventCatalog.gd`，订阅走 `event_bus.subscribe(事件名, 回调, 插件id)`。
