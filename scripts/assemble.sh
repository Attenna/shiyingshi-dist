#!/usr/bin/env bash
# scripts/assemble.sh —— 按 manifest.json 组装交付物（Linux / macOS）。
# 每次运行清空 .work/ 与 dist/，保证可重复执行。
#
# 结束时写出 dist/manifest.lock.json：记录每个仓库实际解析到的 commit SHA（交付追溯凭据）。
# 同一 manifest + 同一 ref ⇒ 逐字节相同的 lock（与 assemble.ps1 输出格式一致）。
#
# 用法：
#   GODOT_BIN=/path/to/godot ./scripts/assemble.sh
#   SKIP_EXPORT=1 ./scripts/assemble.sh
#   LOCK_OUT=/tmp/manifest.lock.json SKIP_EXPORT=1 ./scripts/assemble.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="${1:-$ROOT/manifest.json}"
OUT="${2:-$ROOT/dist}"
WORK="${3:-$ROOT/.work}"
LOCK="${LOCK_OUT:-$OUT/manifest.lock.json}"
GODOT="${GODOT_BIN:-}"
SKIP_EXPORT="${SKIP_EXPORT:-0}"

[ -f "$MANIFEST" ] || { echo "找不到 manifest: $MANIFEST" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "需要 python3 解析 manifest" >&2; exit 1; }

clone_checkout() {
    local repo="$1" ref="$2" dest="$3"
    rm -rf "$dest"
    if git clone --quiet --depth 1 --branch "$ref" "$repo" "$dest" 2>/dev/null; then
        return 0
    fi
    rm -rf "$dest"
    echo "  ref 不是分支/tag，回退到 commit 检出: $ref"
    git clone --quiet --depth 1 "$repo" "$dest"
    git -C "$dest" fetch --quiet --depth 1 origin "$ref"
    git -C "$dest" checkout --quiet --detach FETCH_HEAD
}

copy_plugin() {
    local src="$1" dest="$2" id="$3"
    [ -f "$src/plugin.json" ] || { echo "插件缺少 plugin.json: $id（$src）" >&2; exit 1; }
    mkdir -p "$dest"
    cp -R "$src/." "$dest/"
    find "$dest" -type d -name .godot -prune -exec rm -rf {} +
    # 交付目录只保留运行所需内容：仓库元数据不进 mods/（见 issue #17）。
    rm -rf "$dest/.git"
}

echo "清理输出与工作目录 ..."
rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK"

mapfile -t meta < <(python3 - "$MANIFEST" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding='utf-8-sig'))
print(m['core']['repo'])
print(m['core']['ref'])
print(m['core'].get('subdir', '.'))
for p in m['plugins']:
    if p.get('enabled', True):
        print('\t'.join([p['id'], p['repo'], p['ref'], p['subdir']]))
PY
)
# Windows 版 python3 输出 CRLF，mapfile 只剥 \n 会留下尾部 \r，进而污染 repo / ref / subdir。
for i in "${!meta[@]}"; do meta[$i]="${meta[$i]%$'\r'}"; done
CORE_REPO="${meta[0]}"
CORE_REF="${meta[1]}"
CORE_SUBDIR="${meta[2]}"

# 追溯条目（id / repo / ref / sha），core 始终首位；先落 TSV，最后交 python 出 JSON。
lock_tsv="$WORK/lock.tsv"
: > "$lock_tsv"
add_lock_entry() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >> "$lock_tsv"; }

echo "检出 core: $CORE_REPO@$CORE_REF"
clone_checkout "$CORE_REPO" "$CORE_REF" "$WORK/core"
CORE_DIR="$WORK/core"
[ "$CORE_SUBDIR" = "." ] || CORE_DIR="$WORK/core/$CORE_SUBDIR"
CORE_SHA="$(git -C "$WORK/core" rev-parse HEAD)"
echo "  core commit: $CORE_SHA"
add_lock_entry core "$CORE_REPO" "$CORE_REF" "$CORE_SHA"

mkdir -p "$OUT/mods"
enabled=0
for line in "${meta[@]:3}"; do
    IFS=$'\t' read -r id repo ref subdir <<< "$line"
    if [ "$repo" = "$CORE_REPO" ] && [ "$ref" = "$CORE_REF" ]; then
        src="$WORK/core/$subdir"
        sha="$CORE_SHA"
    else
        echo "检出插件 $id: $repo@$ref"
        clone_checkout "$repo" "$ref" "$WORK/plugins/$id"
        sha="$(git -C "$WORK/plugins/$id" rev-parse HEAD)"
        src="$WORK/plugins/$id/$subdir"
    fi
    copy_plugin "$src" "$OUT/mods/$id" "$id"
    echo "已收集插件: $id（$sha）"
    add_lock_entry "$id" "$repo" "$ref" "$sha"
    enabled=$((enabled + 1))
done

# 交付追溯 lock：即使 SKIP_EXPORT=1 也写出，便于导出前核对 ref / SHA。
mkdir -p "$(dirname "$LOCK")"
python3 - "$lock_tsv" "$LOCK" <<'PY'
import json, sys

entries = []
with open(sys.argv[1], encoding='utf-8') as fh:
    for line in fh:
        line = line.rstrip('\r\n')
        if not line:
            continue
        pid, repo, ref, sha = (field.strip() for field in line.split('\t'))
        entries.append({"id": pid, "repo": repo, "ref": ref, "sha": sha})

doc = {"schema_version": 1, "entries": entries}
with open(sys.argv[2], 'w', encoding='utf-8', newline='\n') as out:
    json.dump(doc, out, ensure_ascii=False, indent=2)
    out.write('\n')
PY
echo "写出交付追溯 lock: $LOCK（$((enabled + 1)) 条：core + $enabled 个插件）"

if [ "$SKIP_EXPORT" != "1" ]; then
    [ -n "$GODOT" ] && [ -x "$GODOT" ] || { echo "请用 GODOT_BIN 指定 Godot 可执行文件" >&2; exit 1; }
    echo "导入 core 资源 ..."
    "$GODOT" --headless --path "$CORE_DIR" --import >/dev/null || true
    echo "导出 Windows Desktop ..."
    "$GODOT" --headless --path "$CORE_DIR" --export-release "Windows Desktop" "$OUT/演播室2.exe"
    [ -f "$OUT/演播室2.exe" ] || { echo "缺少 exe" >&2; exit 1; }
    [ -f "$OUT/演播室2.pck" ] || { echo "缺少 pck" >&2; exit 1; }
fi

echo ""
echo "完成：$enabled 个插件 -> $OUT"
ls -1 "$OUT"
ls -1 "$OUT/mods" 2>/dev/null || true

echo ""
echo "交付追溯（manifest.lock.json）："
while IFS=$'\t' read -r id repo ref sha; do
    printf '  %-22s %-12s %s\n' "$id" "$ref" "$sha"
done < "$lock_tsv"
