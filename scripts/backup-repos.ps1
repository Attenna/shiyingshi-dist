param(
    [string]$Dest = "",
    [string]$SearchRoot = 'D:\Projects',
    [switch]$IncludeSelf
)

# 把每个仓库打成单个 git bundle（含全部分支与 tag），用于冷备份 / 换机迁移。
# bundle 只含**已提交**的历史：工作区里未提交的改动不会被备份，脚本会给出警告。
# 还原：git clone <xxx.bundle> <目标目录>，再把 origin 指回远端仓库。

$ErrorActionPreference = 'Continue'

$distRoot = Split-Path $PSScriptRoot -Parent
if ([string]::IsNullOrWhiteSpace($Dest)) { $Dest = Join-Path $distRoot 'backups' }
if (-not (Test-Path -LiteralPath $SearchRoot)) { throw "SearchRoot 不存在: $SearchRoot" }
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
$Dest = (Resolve-Path -LiteralPath $Dest).Path

Write-Host "搜索根目录: $SearchRoot"
Write-Host "备份输出: $Dest"
Write-Host ""

$coreName = 'Arknights-Theurgy-Cup-Like-Streaming-Assistant'
$repos = @(Get-ChildItem -LiteralPath $SearchRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'shiyingshi-*' -or $_.Name -eq $coreName } |
    ForEach-Object { $_.FullName })

# 自备份：dist 仓库可能不在 SearchRoot 下，或被上面的过滤排除
if ($IncludeSelf -and ($repos -notcontains $distRoot)) { $repos += $distRoot }
if (-not $IncludeSelf) { $repos = @($repos | Where-Object { $_ -ne $distRoot }) }

if ($repos.Count -eq 0) {
    Write-Warning "在 $SearchRoot 下没有匹配的仓库（期望 $coreName 或 shiyingshi-*）"
}

$rows = @()
foreach ($repo in ($repos | Sort-Object)) {
    $name = Split-Path $repo -Leaf
    if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
        $rows += [pscustomobject]@{ 仓库 = $name; 分支 = ''; HEAD = ''; 'bundle(KB)' = ''; 状态 = '跳过（不是 git 仓库）' }
        continue
    }

    $branch = (git -C $repo rev-parse --abbrev-ref HEAD 2>&1 | Out-String).Trim()
    $sha = (git -C $repo rev-parse --short HEAD 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        $rows += [pscustomobject]@{ 仓库 = $name; 分支 = ''; HEAD = ''; 'bundle(KB)' = ''; 状态 = '失败（不是有效仓库）' }
        continue
    }

    $dirty = ((git -C $repo status --porcelain 2>&1 | Out-String).Trim().Length -gt 0)

    $bundle = Join-Path $Dest ("{0}.bundle" -f $name)
    Remove-Item -LiteralPath $bundle -Force -ErrorAction SilentlyContinue
    git -C $repo bundle create $bundle --all 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $bundle)) {
        $rows += [pscustomobject]@{ 仓库 = $name; 分支 = $branch; HEAD = $sha; 'bundle(KB)' = ''; 状态 = '失败（bundle create）' }
        continue
    }

    # 校验必须在源仓库内执行（bundle 里的对象要从仓库里取）
    git -C $repo bundle verify $bundle 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $rows += [pscustomobject]@{ 仓库 = $name; 分支 = $branch; HEAD = $sha; 'bundle(KB)' = ''; 状态 = '失败（bundle verify）' }
        continue
    }

    $sizeKb = [math]::Round(((Get-Item -LiteralPath $bundle).Length) / 1KB, 1)
    $status = 'OK'
    if ($dirty) { $status = 'OK（工作区有未提交改动，未备份）' }
    $rows += [pscustomobject]@{ 仓库 = $name; 分支 = $branch; HEAD = $sha; 'bundle(KB)' = $sizeKb; 状态 = $status }
}

Write-Host "备份结果:"
$rows | Format-Table -AutoSize 仓库, 分支, HEAD, 'bundle(KB)', 状态

$failed = @($rows | Where-Object { $_.状态 -like '失败*' })
if ($failed.Count -gt 0) {
    throw "$($failed.Count) 个仓库备份失败：$($failed.仓库 -join ', ')"
}

$totalKb = [math]::Round((($rows | Where-Object { $_.'bundle(KB)' -ne '' } | Measure-Object -Property 'bundle(KB)' -Sum).Sum), 1)
Write-Host "完成：$($rows.Count) 个仓库，合计 $totalKb KB -> $Dest"
Write-Host "还原示例：git clone `"$Dest\<仓库名>.bundle`" <目标目录>"
Write-Host "还原后如需推送：git -C <目标目录> remote set-url origin <仓库 URL>"
