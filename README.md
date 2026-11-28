# shiyingshi-dist — 演播室2 交付组装

把 **core 仓库**与各插件仓库按 `manifest.json` 组装成直播团队拿到的单一文件夹：

```
dist/
├── 演播室2.exe
├── 演播室2.pck
└── mods/
    ├── control_panel_base/
    ├── life_game/
    ├── main_vision/
    ├── player_database/
    ├── scene_manager_panel/
    └── streaming_arena/
```

交付结构与拆分前一致；`mods/` 是运行时的插件根目录，插件源码在各自独立仓库。

## 插件仓库

| 插件 | 仓库 | tag |
|---|---|---|
| `control_panel_base` | `shiyingshi-plugin-control-panel-base` | `v1.0.0` |
| `life_game` | `shiyingshi-plugin-life-game` | `v1.0.0` |
| `main_vision` | `shiyingshi-plugin-main-vision` | `v1.0.0` |
| `player_database` | `shiyingshi-plugin-player-database` | `v1.0.0` |
| `scene_manager_panel` | `shiyingshi-plugin-scene-manager-panel` | `v1.0.0` |
| `streaming_arena` | `shiyingshi-plugin-streaming-arena` | `v1.0.0` |

## 用法

```powershell
# Windows（需要 Godot 4.5.1 mono 与 4.5.1.stable.mono 导出模板）
.\scripts\assemble.ps1 -Godot "D:\Godot_v4.5.1-stable_mono_win64\Godot_v4.5.1-stable_mono_win64_console.exe"

# 只收集插件、不导出 exe/pck（本地快速检查）
.\scripts\assemble.ps1 -SkipExport
```

```bash
# Linux / macOS（需要 GODOT_BIN 指向 Godot 4.5.1 mono 可执行文件）
GODOT_BIN=/path/to/godot ./scripts/assemble.sh
```

产物在 `dist/`，每次运行会先清空 `.work/` 与 `dist/`，因此可重复执行。

脚本结束时会写出 `dist/manifest.lock.json`（可用 `-LockOut` / `LOCK_OUT` 改路径），
记录本次组装中 core 与每个插件**实际解析到的 commit SHA**。相同 manifest + 相同 ref
⇒ 逐字节相同的 lock；exe / pck 内嵌时间戳，二进制本身不承诺逐字节可复现。

## 开发引导（把插件检出到内核仓库的 plugins/）

`assemble` 产出的是「交付形态」（`mods/`），而内核仓库的编辑器只认 `plugins/`。开发时用引导脚本
按 manifest 把各插件仓库检出 / 更新到 `<core 仓库>/plugins/<id>`：

```powershell
.\scripts\bootstrap-dev.ps1 -CoreRoot D:\Projects\Arknights-Theurgy-Cup-Like-Streaming-Assistant
.\scripts\bootstrap-dev.ps1 -CoreRoot ... -Update    # 快进更新，脏工作区自动跳过
.\scripts\bootstrap-dev.ps1 -CoreRoot ... -DryRun    # 只打印计划，不写盘
```

```bash
bash ./scripts/bootstrap-dev.sh --core /path/to/core [--update] [--dry-run]
```

- 只写 `<core>/plugins/`，不碰 `dist/`，也不改动任何插件仓库内容；脚本会检查 `plugins/` 是否被
  `.gitignore` 忽略，未忽略时给出警告（避免检出内容被误提交）。
- 目录状态：`新增` / `已存在` / `已是最新` / `更新`（仅 `--ff-only`）/ `跳过（工作区有改动）` /
  `跳过（远端不符）` / `跳过（游离 HEAD）` / `跳过（未启用）` / `失败`；任一失败退出码为 1。
- `core` 自身不引导（它就是 `-CoreRoot`）。

## 行尾策略

`.gitattributes` 规定仓库内统一 LF、脚本检出口按平台默认（`*.sh` → `eol=lf`，`*.ps1` → `eol=crlf`）。
`assemble.sh` 仍保留 CR 归一化防御（Windows 上手工改过的脚本可能带 `\r`），即使行尾策略被绕过，
repo / ref 也不会被 `\r` 污染。

## 新增插件：从模板复制

`templates/plugin/` 是一个能直接跑 CI 的插件仓库最小骨架（`smoke.yml` + `_tests` 占位测试 + `.gitignore`）：

```powershell
# 在新建的插件仓库根目录执行
Copy-Item <dist>\templates\plugin\.github -Recurse -Force .
Copy-Item <dist>\templates\plugin\_tests -Recurse -Force .
Copy-Item <dist>\templates\plugin\.gitignore -Force .
```

复制后必须逐条过一遍 [`templates/plugin/README.md`](templates/plugin/README.md) 的「复制后必须改」清单，
然后在本仓库 `manifest.json` 注册并跑一次 `assemble.ps1 -SkipExport` 确认插件出现在 `dist/mods/<id>/`。

## 备份与还原

`scripts/backup-repos.ps1` 把每个仓库打成**单个 git bundle**（含全部分支与 tag），用于冷备份 / 换机迁移：

```powershell
.\scripts\backup-repos.ps1                                 # 默认备份 D:\Projects 下的 8 个仓库到 backups/
.\scripts\backup-repos.ps1 -Dest E:\backup -IncludeSelf    # 指定目录，并把 dist 仓库也备份进去
```

- 每个仓库产出 `backups/<仓库名>.bundle`，脚本会在**源仓库内**执行 `git bundle verify` 校验后才算成功；
- bundle 只含**已提交**历史：工作区有未提交改动时状态列会显式标注「未备份」，不会静默丢改动；
- `backups/` 已在 `.gitignore` 中，不会被误提交；体积参考：core 约 310 MB、`streaming_arena` 约 20 MB，其余 &lt;3 MB；
- 还原：`git clone backups\<仓库名>.bundle <目标目录>`，再
  `git -C <目标目录> remote set-url origin <仓库 URL>` 指回远端。

## manifest.json

```json
{
  "core":   { "repo": "...", "ref": "core-v2.0.0", "subdir": "." },
  "plugins": [
    { "id": "...", "repo": "...", "ref": "v1.0.0", "subdir": ".", "enabled": true }
  ]
}
```

- `ref` 可以是分支、tag 或 commit；
- **`core.ref` 发布时必须指向当期 core tag**（如 `core-v2.0.0`）。指向 `main` 这类分支会让
  「同一份 manifest」随时间产出不同交付物；只有开发期排查才临时这么做，并在发布前改回 tag。
- `enabled: false` 的条目会被跳过并打印提示；
- 插件条目指向各自独立仓库 + tag（`subdir: "."` 表示仓库根目录即插件目录）；
- `core` 指向内核仓库，只包含 `core/`、`src/` 与文档，不再携带插件源码。

### 交付追溯：`manifest.lock.json`

组装结束写出的 `dist/manifest.lock.json` 是**交付追溯凭据**，回答「这个 exe 配的是哪些版本」：

```json
{
  "schema_version": 1,
  "entries": [
    { "id": "core", "repo": "https://...", "ref": "core-v2.0.0", "sha": "<40 位 commit>" },
    { "id": "control_panel_base", "repo": "https://...", "ref": "v1.0.0", "sha": "<40 位 commit>" }
  ]
}
```

- core 条目固定排首位，其余按 manifest 中 `enabled` 插件的顺序；
- `sha` 是完整 40 位 commit，可用 `git cat-file -p <sha>` 在内核 / 插件仓库里定位源码；
- 内容幂等：同一 manifest + 同一 ref，两次运行产出逐字节相同的 lock（键顺序与缩进固定）；
- 发布 artifact 会包含该文件（见 CI 一节），用户报障时可据此核对插件版本。

## CI

`.github/workflows/release.yml` 在 Windows runner 上安装 Godot 4.5.1 mono 与导出模板，
运行 `assemble.ps1` 后依次校验，最后上传 `dist/` artifact（含 `manifest.lock.json`）：

1. **交付结构**：`dist/mods` 的插件数量与 `manifest.json` 中 `enabled` 条目**严格相等**
   （多一个 / 少一个都失败）；目录不得含 `.git` / `.godot`；`manifest.lock.json` 必须存在。
2. **组装后冒烟**：release 模板是 GUI 子系统、stdout 不可捕获，因此用同一份 core 检出做
   debug 导出并借 `*.console.exe` 取真实启动日志；逐个断言 `插件已加载并启用: <id>`、无 `SCRIPT ERROR`，
   且 **任何 `ERROR` 行都失败**。唯一例外是无头模式伪错误 `Window N spawned at invalid position`
   （无真实屏幕所致，窗口运行无此问题，内核 AGENTS.md 已登记），脚本单独计数并在日志里注明。
   issue #18（部署态 `.import` 资源不可解析）在 main-vision / streaming-arena `v1.1.0` 改为运行时
   读文件后修复，原先 37 条资源基线已全部删除，**不再有任何资源类豁免**。

3. **铁律禁令**：另有 `.github/workflows/plugin-bans.yml`（`pull_request` / `push main` / 手动触发），
   组装 `dist/mods` 后对全部插件全量跑三条铁律 grep（内核仓库的 `ci.yml` 只扫 `plugins/`，
   多仓库拆分后已失去覆盖），命中即失败；插件数量与 manifest 不一致同样失败，避免空跑。

`release.yml` 手动触发或推送 `v*` tag 时运行。
