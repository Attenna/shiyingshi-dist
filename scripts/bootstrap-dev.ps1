param(
    [Parameter(Mandatory = $true)][string]$CoreRoot,
    [switch]$Update,
    [switch]$DryRun,
    [string]$Manifest = ""
)

# 开发引导：按 manifest.json 把各插件仓库检出到 <core 仓库>/plugins/<id>，
# 供本地开发 / 内核仓库的编辑器直接识别（编辑器只认 plugins/，不认 mods/）。
# 本脚本只写 <core>/plugins/，不碰交付产物，也不修改任何插件仓库内容。

# 原生命令（git）失败不会抛异常，故 EAP 用 Continue + 显式检查 $LASTEXITCODE；
# 真正需要终止时用 throw（throw 不受 EAP 影响）。
$ErrorActionPreference = 'Continue'

if ([string]::IsNullOrWhiteSpace($Manifest)) {
    $Manifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'manifest.json'
}
if (-not (Test-Path -LiteralPath $Manifest)) {
    throw "找不到 manifest.json: $Manifest"
}
if (-not (Test-Path -LiteralPath (Join-Path $CoreRoot 'project.godot'))) {
    throw "CoreRoot 不像内核仓库（缺少 project.godot）: $CoreRoot"
}
$pluginsRoot = Join-Path $CoreRoot 'plugins'

Write-Host "manifest: $Manifest"
Write-Host "core 仓库: $CoreRoot"
Write-Host "插件目录: $pluginsRoot"
if ($DryRun) { Write-Host "（DryRun：只打印计划，不写盘）" }
Write-Host ""

# plugins/ 应被内核仓库忽略；若被跟踪，检出会被误提交
git -C $CoreRoot check-ignore -q plugins/ 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Warning "内核仓库未忽略 plugins/，检出内容可能被误提交（建议加入 .gitignore：plugins/）"
}

$manifestData = Get-Content -LiteralPath $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json
$entries = @()
$entries += [pscustomobject]@{ id = 'core'; repo = [string]$manifestData.core.repo }
foreach ($plugin in $manifestData.plugins) {
    $enabled = $true
    if ($plugin.PSObject.Properties.Name -contains 'enabled') { $enabled = [bool]$plugin.enabled }
    if (-not $enabled) {
        $entries += [pscustomobject]@{ id = [string]$plugin.id; repo = [string]$plugin.repo; skipped = $true }
        continue
    }
    $entries += [pscustomobject]@{ id = [string]$plugin.id; repo = [string]$plugin.repo; skipped = $false }
}

$results = @()
foreach ($entry in $entries) {
    if ($entry.id -eq 'core') { continue }   # core 已在本地，不引导
    if ($entry.skipped) {
        $results += [pscustomobject]@{ id = $entry.id; status = '跳过（未启用）'; detail = '' }
        continue
    }

    $target = Join-Path $pluginsRoot $entry.id
    $expectedRepo = $entry.repo

    if (-not (Test-Path -LiteralPath $target)) {
        if ($DryRun) {
            $results += [pscustomobject]@{ id = $entry.id; status = '将新增'; detail = $expectedRepo }
            continue
        }
        try {
            New-Item -ItemType Directory -Force -Path $pluginsRoot | Out-Null
            git clone --quiet $expectedRepo $target
            if ($LASTEXITCODE -ne 0) { throw "git clone 失败（exit $LASTEXITCODE）" }
            if (-not (Test-Path -LiteralPath (Join-Path $target 'plugin.json'))) {
                throw "检出后缺少 plugin.json（$expectedRepo 可能不是插件仓库）"
            }
            $sha = (git -C $target rev-parse --short HEAD)
            $results += [pscustomobject]@{ id = $entry.id; status = '新增'; detail = $sha }
        }
        catch {
            $results += [pscustomobject]@{ id = $entry.id; status = '失败'; detail = $_.Exception.Message }
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
        }
        continue
    }

    if (-not (Test-Path -LiteralPath (Join-Path $target '.git'))) {
        $results += [pscustomobject]@{ id = $entry.id; status = '跳过（目录非 git 仓库）'; detail = $target }
        continue
    }

    $origin = (git -C $target remote get-url origin 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { $origin = '' }
    if ($origin -and ($origin -ne $expectedRepo.Trim())) {
        $results += [pscustomobject]@{ id = $entry.id; status = '跳过（远端不符）'; detail = "$origin ≠ $expectedRepo" }
        continue
    }

    if (-not $Update) {
        $sha = (git -C $target rev-parse --short HEAD)
        $results += [pscustomobject]@{ id = $entry.id; status = '已存在（加 -Update 可更新）'; detail = $sha }
        continue
    }

    $dirty = git -C $target status --porcelain
    if ($dirty) {
        $results += [pscustomobject]@{ id = $entry.id; status = '跳过（工作区有改动）'; detail = '先提交或 stash 再更新' }
        continue
    }

    $branch = (git -C $target rev-parse --abbrev-ref HEAD)
    if ($branch -eq 'HEAD') {
        $results += [pscustomobject]@{ id = $entry.id; status = '跳过（游离 HEAD）'; detail = '切回分支后再更新' }
        continue
    }

    if ($DryRun) {
        $results += [pscustomobject]@{ id = $entry.id; status = '将更新'; detail = "origin/$branch" }
        continue
    }

    $before = (git -C $target rev-parse --short HEAD)
    git -C $target fetch --quiet --all --prune
    $ff = git -C $target merge --ff-only --quiet "origin/$branch" 2>&1
    if ($LASTEXITCODE -ne 0) {
        $results += [pscustomobject]@{ id = $entry.id; status = '跳过（无法快进）'; detail = '本地分支已分叉，需手工处理' }
        continue
    }
    $after = (git -C $target rev-parse --short HEAD)
    if ($before -eq $after) {
        $results += [pscustomobject]@{ id = $entry.id; status = '已是最新'; detail = $after }
    }
    else {
        $results += [pscustomobject]@{ id = $entry.id; status = '更新'; detail = "$before → $after" }
    }
}

Write-Host ""
Write-Host "引导结果:"
$results | Format-Table -AutoSize id, status, detail

$failed = @($results | Where-Object { $_.status -eq '失败' })
if ($failed.Count -gt 0) {
    throw "$($failed.Count) 个插件引导失败：$($failed.id -join ', ')"
}
Write-Host "完成：$(@($results | Where-Object { $_.status -in @('新增', '更新', '已是最新') }).Count) 个插件就绪，共 $($results.Count) 条记录"
