#!/usr/bin/env bash
# 开发引导：按 manifest.json 把各插件仓库检出到 <core 仓库>/plugins/<id>，
# 供本地开发 / 内核仓库的编辑器直接识别（编辑器只认 plugins/，不认 mods/）。
# 本脚本只写 <core>/plugins/，不碰交付产物，也不修改任何插件仓库内容。
#
# 用法：bash ./scripts/bootstrap-dev.sh --core <core 仓库路径> [--update] [--dry-run] [--manifest <path>]
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
manifest="$script_dir/../manifest.json"
core=""
update=0
dry_run=0

while [ $# -gt 0 ]; do
    case "$1" in
        --core) core="${2:-}"; shift 2 ;;
        --update) update=1; shift ;;
        --dry-run) dry_run=1; shift ;;
        --manifest) manifest="${2:-}"; shift 2 ;;
        -h|--help)
            echo "用法: $0 --core <core 仓库路径> [--update] [--dry-run] [--manifest <path>]"
            exit 0 ;;
        *) echo "未知参数: $1" >&2; exit 2 ;;
    esac
done

[ -n "$core" ] || { echo "缺少 --core <core 仓库路径>" >&2; exit 2; }
[ -f "$manifest" ] || { echo "找不到 manifest.json: $manifest" >&2; exit 1; }
[ -f "$core/project.godot" ] || { echo "CoreRoot 不像内核仓库（缺少 project.godot）: $core" >&2; exit 1; }

plugins_root="$core/plugins"
echo "manifest: $manifest"
echo "core 仓库: $core"
echo "插件目录: $plugins_root"
if [ "$dry_run" -eq 1 ]; then echo "（DryRun：只打印计划，不写盘）"; fi
echo

if ! git -C "$core" check-ignore -q plugins/ 2>/dev/null; then
    echo "警告：内核仓库未忽略 plugins/，检出内容可能被误提交（建议加入 .gitignore：plugins/）" >&2
fi

# 每个插件一行：id<SEP>repo<SEP>是否启用(1/0)，用 python3 读 manifest 保证 Unicode 正确
meta_file="$(mktemp)"
trap 'rm -f "$meta_file"' EXIT
python3 - "$manifest" > "$meta_file" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1], encoding="utf-8-sig"))
for plugin in doc.get("plugins", []):
    enabled = plugin.get("enabled", True)
    print("{}\t{}\t{}".format(plugin["id"], plugin["repo"], 1 if enabled else 0))
PY

SEP=$'\t'
fails=0
rows=()
while IFS=$'\t' read -r id repo enabled; do
    id="${id%$'\r'}"; repo="${repo%$'\r'}"; enabled="${enabled%$'\r'}"
    [ -n "$id" ] || continue
    if [ "$enabled" != "1" ]; then
        rows+=("$id${SEP}跳过（未启用）${SEP}")
        continue
    fi

    target="$plugins_root/$id"
    if [ ! -d "$target" ]; then
        if [ "$dry_run" -eq 1 ]; then
            rows+=("$id${SEP}将新增${SEP}$repo")
            continue
        fi
        mkdir -p "$plugins_root"
        if git clone --quiet "$repo" "$target"; then
            if [ ! -f "$target/plugin.json" ]; then
                echo "检出后缺少 plugin.json: $repo" >&2
                rm -rf "$target"
                rows+=("$id${SEP}失败${SEP}$repo 可能不是插件仓库")
                fails=$((fails + 1))
                continue
            fi
            rows+=("$id${SEP}新增${SEP}$(git -C "$target" rev-parse --short HEAD)")
        else
            rows+=("$id${SEP}失败${SEP}clone 出错")
            fails=$((fails + 1))
        fi
        continue
    fi

    if [ ! -d "$target/.git" ]; then
        rows+=("$id${SEP}跳过（目录非 git 仓库）${SEP}$target")
        continue
    fi

    origin="$(git -C "$target" remote get-url origin 2>/dev/null || true)"
    if [ -n "$origin" ] && [ "$origin" != "$repo" ]; then
        rows+=("$id${SEP}跳过（远端不符）${SEP}$origin ≠ $repo")
        continue
    fi

    if [ "$update" -eq 0 ]; then
        rows+=("$id${SEP}已存在（加 --update 可更新）${SEP}$(git -C "$target" rev-parse --short HEAD)")
        continue
    fi

    if [ -n "$(git -C "$target" status --porcelain)" ]; then
        rows+=("$id${SEP}跳过（工作区有改动）${SEP}先提交或 stash 再更新")
        continue
    fi

    branch="$(git -C "$target" rev-parse --abbrev-ref HEAD)"
    if [ "$branch" = "HEAD" ]; then
        rows+=("$id${SEP}跳过（游离 HEAD）${SEP}切回分支后再更新")
        continue
    fi

    if [ "$dry_run" -eq 1 ]; then
        rows+=("$id${SEP}将更新${SEP}origin/$branch")
        continue
    fi

    before="$(git -C "$target" rev-parse --short HEAD)"
    git -C "$target" fetch --quiet --all --prune
    if ! git -C "$target" merge --ff-only --quiet "origin/$branch"; then
        rows+=("$id${SEP}跳过（无法快进）${SEP}本地分支已分叉，需手工处理")
        continue
    fi
    after="$(git -C "$target" rev-parse --short HEAD)"
    if [ "$before" = "$after" ]; then
        rows+=("$id${SEP}已是最新${SEP}$after")
    else
        rows+=("$id${SEP}更新${SEP}$before → $after")
    fi
done < "$meta_file"

echo
echo "引导结果:"
ready=0
for row in "${rows[@]}"; do
    id="${row%%${SEP}*}"
    rest="${row#*${SEP}}"
    status="${rest%%${SEP}*}"
    detail="${rest#*${SEP}}"
    printf '  %-22s %-26s %s\n' "$id" "$status" "$detail"
    case "$status" in
        新增|更新|已是最新) ready=$((ready + 1)) ;;
    esac
done
if [ "$fails" -gt 0 ]; then
    echo "$fails 个插件引导失败" >&2
    exit 1
fi
echo "完成：$ready 个插件就绪，共 ${#rows[@]} 条记录"
