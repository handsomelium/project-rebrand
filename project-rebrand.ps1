<#
SYNOPSIS
  Java / Maven 开源项目"一键改名"工具 —— 把开源项目变成自己/公司的项目。
  推荐用法：把本文件和 "一键项目改名.bat" 放到项目根目录，双击 bat 打开图形界面。
  命令行用法（可选，便于自动化）：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\project-rebrand.ps1 -Cli `
      -ProjectRoot "D:\code\ruoyi" -OldPackage com.ruoyi -NewPackage com.liu `
      -OldClassPrefix RuoYi -NewClassPrefix Liu -OldKeyword ruoyi -NewKeyword liu-plus `
      -OldAuthor zhangsan -NewAuthor lisi -NewRootName liu-plus
  退出码：0 正常；10 已完成修改且需要重命名根目录（由 bat 收尾）；1 参数错误；2 执行失败。
#>
param(
  [string]$ProjectRoot = $PSScriptRoot,
  [switch]$Cli,
  [switch]$WhatIf,
  [switch]$NoBackup,
  [switch]$NoRenameFiles,
  [switch]$RemoveGit,
  [switch]$RemoveGithub,
  [switch]$SelfTest,
  [string]$OldPackage,   [string]$NewPackage,
  [string]$OldClassPrefix, [string]$NewClassPrefix,
  [string]$OldKeyword,   [string]$NewKeyword,
  [string]$OldAuthor,    [string]$NewAuthor,
  [string]$OldCompany,   [string]$NewCompany,
  [string]$NewRootName,
  [string[]]$CustomPairs
)

$ErrorActionPreference = "Stop"
$script:RootRenamePending = $false

# ============================ 基础函数 ============================

$script:SkipDirs = @(".git",".svn",".hg","target","node_modules",".idea",".vscode",".settings","dist","build","out","bin","logs",".gradle",".next","coverage",".rebrand_tmp")
$script:SkipExts = @(".jar",".war",".ear",".class",".png",".jpg",".jpeg",".gif",".bmp",".ico",".webp",".woff",".woff2",".ttf",".eot",".otf",".zip",".gz",".tar",".rar",".7z",".pdf",".doc",".docx",".xls",".xlsx",".ppt",".pptx",".so",".dll",".exe",".bin",".dat",".keystore",".jks",".mp3",".mp4",".avi",".swf",".map",".min.js",".min.css",".pyc",".woff2")

function New-Logger([scriptblock]$Sink) {
  if ($Sink) { return $Sink }
  return { param([string]$m) Write-Host $m }
}

function Get-ProjPaths([string]$Root, [switch]$IncludeDirs, [int]$Cap = 0) {
  $files = New-Object System.Collections.Generic.List[string]
  $dirs  = New-Object System.Collections.Generic.List[string]
  $stack = New-Object System.Collections.Generic.Stack[string]
  $stack.Push($Root)
  while ($stack.Count -gt 0) {
    $d = $stack.Pop()
    try { $entries = Get-ChildItem -LiteralPath $d -Force -ErrorAction Stop } catch { continue }
    foreach ($e in $entries) {
      if ($e.PSIsContainer) {
        if ($script:SkipDirs -contains $e.Name) { continue }
        $dirs.Add($e.FullName)
        $stack.Push($e.FullName)
      } else {
        $ext = $e.Extension.ToLowerInvariant()
        if ($script:SkipExts -contains $ext) { continue }
        $files.Add($e.FullName)
        if ($Cap -gt 0 -and $files.Count -ge $Cap) { return ,@($files.ToArray(), $dirs.ToArray()) }
      }
    }
  }
  return ,@($files.ToArray(), $dirs.ToArray())
}

function Read-ProjText([string]$Path) {
  $bytes = [System.IO.File]::ReadAllBytes($Path)
  if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
    $enc = New-Object System.Text.UTF8Encoding($true)
    return @{ Text = $enc.GetString($bytes, 3, $bytes.Length - 3); Enc = $enc }
  }
  if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
    $enc = [System.Text.Encoding]::Unicode
    return @{ Text = $enc.GetString($bytes, 2, $bytes.Length - 2); Enc = $enc }
  }
  if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
    $enc = [System.Text.Encoding]::BigEndianUnicode
    return @{ Text = $enc.GetString($bytes, 2, $bytes.Length - 2); Enc = $enc }
  }
  $strict = New-Object System.Text.UTF8Encoding($false, $true)
  try { $text = $strict.GetString($bytes) }
  catch {
    $enc = [System.Text.Encoding]::GetEncoding(936)
    return @{ Text = $enc.GetString($bytes); Enc = $enc }
  }
  return @{ Text = $text; Enc = (New-Object System.Text.UTF8Encoding($false)) }
}

function Get-UcFirst([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return $s }
  return $s.Substring(0,1).ToUpperInvariant() + $s.Substring(1)
}
function Get-Pascal([string]$s) {
  $parts = $s -split "[-_ ]+" | Where-Object { $_ -ne "" }
  return (($parts | ForEach-Object { Get-UcFirst $_ }) -join "")
}

# ============================ 替换规则 ============================

function Build-Rules($cfg, $Log) {
  $list = New-Object System.Collections.Generic.List[object]
  $add = {
    param([string]$o, [string]$n, [string]$k)
    if ([string]::IsNullOrEmpty($o) -or [string]::IsNullOrEmpty($n) -or $o -ceq $n) { return }
    $list.Add(@{ Old = $o; New = $n; Kind = $k })
  }
  if ($cfg.OldPackage -and $cfg.NewPackage) {
    & $add $cfg.OldPackage $cfg.NewPackage "包名"
    & $add ($cfg.OldPackage -replace "\.", "/") ($cfg.NewPackage -replace "\.", "/") "包名(路径)"
    & $add ($cfg.OldPackage -replace "\.", "\") ($cfg.NewPackage -replace "\.", "\") "包名(路径)"
  }
  if ($cfg.OldClassPrefix -and $cfg.NewClassPrefix) { & $add $cfg.OldClassPrefix $cfg.NewClassPrefix "类名前缀" }
  if ($cfg.OldKeyword -and $cfg.NewKeyword) {
    $ok = $cfg.OldKeyword; $nk = $cfg.NewKeyword
    & $add $ok $nk "项目标识"
    & $add $ok.ToUpperInvariant() (($nk -replace "[-_ ]+", "_").ToUpperInvariant()) "项目标识(大写)"
    & $add (Get-UcFirst $ok) (Get-Pascal $nk) "项目标识(首字母大写)"
  }
  if ($cfg.OldAuthor -and $cfg.NewAuthor)   { & $add $cfg.OldAuthor $cfg.NewAuthor "作者" }
  if ($cfg.OldCompany -and $cfg.NewCompany) { & $add $cfg.OldCompany $cfg.NewCompany "公司/品牌" }
  foreach ($p in @($cfg.CustomPairs)) {
    if ([string]::IsNullOrWhiteSpace($p)) { continue }
    $i = $p.IndexOf("=")
    if ($i -lt 1) { & $Log ("[警告] 自定义替换格式应为 旧内容=新内容，已跳过：{0}" -f $p); continue }
    & $add $p.Substring(0, $i).Trim() $p.Substring($i + 1).Trim() "自定义"
  }
  $seen = New-Object System.Collections.Hashtable; $uniq = New-Object System.Collections.Generic.List[object]
  foreach ($r in $list) {
    if ($seen.ContainsKey($r.Old)) { & $Log ("[警告] 替换源重复，保留先定义的规则：{0}" -f $r.Old); continue }
    $seen[$r.Old] = $true; $uniq.Add($r)
  }
  $sorted = @($uniq | Sort-Object { $_.Old.Length } -Descending)
  $map = New-Object System.Collections.Hashtable; $olds = @()
  foreach ($r in $sorted) { $map[$r.Old] = $r.New; $olds += [regex]::Escape($r.Old) }
  $rx = $null
  if ($olds.Count -gt 0) { $rx = [regex]($olds -join "|") }
  return @{ Rules = $sorted; Map = $map; Rx = $rx }
}

function Apply-Rules([string]$Text, $R, [hashtable]$Counter) {
  if ($null -eq $R.Rx -or $null -eq $Text -or $Text.Length -eq 0) { return $Text }
  $evaluator = [System.Text.RegularExpressions.MatchEvaluator]{
    param($m)
    $v = $m.Value
    if ($Counter) { if ($Counter.ContainsKey($v)) { $Counter[$v]++ } else { $Counter[$v] = 1 } }
    return $R.Map[$v]
  }
  return $R.Rx.Replace($Text, $evaluator)
}

# ============================ 校验 ============================

function Validate-Config($cfg, $Log) {
  $hasPair = $false
  foreach ($k in @("OldPackage","OldClassPrefix","OldKeyword","OldAuthor","OldCompany")) {
    $o = $cfg[$k]; $n = $cfg["New" + $k.Substring(3)]
    if ($o -and $n) { $hasPair = $true }
  }
  foreach ($p in @($cfg.CustomPairs)) { if ($p -and $p.IndexOf("=") -ge 1) { $hasPair = $true } }
  $rootRename = ($cfg.NewRootName -and $cfg.NewRootName -ne (Split-Path $cfg.Root -Leaf))
  if (-not $hasPair -and -not $rootRename) { throw "请至少填写一组替换（包名/类名前缀/项目标识/作者/公司/自定义），或填写新的根目录名。" }
  if ($cfg.NewPackage -and $cfg.NewPackage -notmatch "^[A-Za-z_][A-Za-z0-9_]*(.[A-Za-z_][A-Za-z0-9_]*)*$") { throw ("新包名不合法：{0}（应形如 com.liu）" -f $cfg.NewPackage) }
  if ($cfg.NewClassPrefix -and $cfg.NewClassPrefix -notmatch "^[A-Za-z_][A-Za-z0-9_]*$") { throw ("新类名前缀不合法：{0}（只能是字母/数字/下划线，不能含 - ）" -f $cfg.NewClassPrefix) }
  if ($cfg.NewKeyword -and $cfg.NewKeyword -notmatch "^[A-Za-z0-9][A-Za-z0-9._-]*$") { throw ("新项目标识不合法：{0}" -f $cfg.NewKeyword) }
  if ($rootRename) {
    if ($cfg.NewRootName -match '[\/:*?"<>|]') { throw ("新根目录名含非法字符：{0}" -f $cfg.NewRootName) }
    if (Test-Path -LiteralPath (Join-Path (Split-Path $cfg.Root -Parent) $cfg.NewRootName)) { throw ("目标目录已存在：{0}" -f $cfg.NewRootName) }
  }
  if ($cfg.NewPackage -and $cfg.OldPackage -and $cfg.NewPackage.Contains($cfg.OldPackage)) { & $Log "[提示] 新包名仍包含旧包名，再次运行可能重复替换，请确认这是有意为之。" }
  if ($cfg.NewKeyword -and $cfg.OldKeyword -and $cfg.NewKeyword.Contains($cfg.OldKeyword)) { & $Log "[提示] 新标识仍包含旧标识（如 ruoyi -> ruoyi-plus），属正常用法；但请勿对同一项目重复运行。" }
  return $true
}

# ============================ 目录/文件操作 ============================

function Get-PackageDirs([string]$Root, [string]$OldPackage) {
  $suffix = "\" + ($OldPackage -replace "\.", "\")
  $all = Get-ProjPaths $Root -IncludeDirs
  $hits = @($all[1] | Where-Object { $_.EndsWith($suffix, [System.StringComparison]::OrdinalIgnoreCase) } | Sort-Object { $_.Length })
  return ,$hits
}

function Move-PackageDirs([string]$Root, $cfg, $R, $Log) {
  $hits = Get-PackageDirs $Root $cfg.OldPackage
  if ($hits.Count -eq 0) { & $Log "[提示] 未找到旧包名对应的目录（可能已改过）。"; return 0 }
  $newRel = $cfg.NewPackage -replace "\.", "\"
  $moved = New-Object System.Collections.Generic.List[string]
  $count = 0
  foreach ($d in $hits) {
    $skip = $false
    foreach ($m in $moved) { if ($d.StartsWith($m + "\", [System.StringComparison]::OrdinalIgnoreCase)) { $skip = $true; break } }
    if ($skip) { continue }
    $parent = Split-Path $d -Parent
    $base = $d
    $segCount = @($cfg.OldPackage -split "\.").Count
    for ($si = 0; $si -lt $segCount; $si++) { $base = Split-Path $base -Parent }
    $dest = Join-Path $base $newRel
    if (Test-Path -LiteralPath $dest) {
      & $Log ("[合并] 目标已存在，逐个合并子项：{0}" -f $dest)
      foreach ($c in @(Get-ChildItem -LiteralPath $d -Force)) {
        $t = Join-Path $dest $c.Name
        if (Test-Path -LiteralPath $t) { & $Log ("[警告] 目标已存在，跳过：{0}" -f $t); continue }
        Move-Item -LiteralPath $c.FullName -Destination $t
      }
      if (@(Get-ChildItem -LiteralPath $d -Force).Count -eq 0) { Remove-Item -LiteralPath $d -Force }
    } else {
      $destParent = Split-Path $dest -Parent
      if (-not (Test-Path -LiteralPath $destParent)) { New-Item -ItemType Directory -Path $destParent -Force | Out-Null }
      Move-Item -LiteralPath $d -Destination $dest
      & $Log ("[移动] {0}  ->  {1}" -f $d, $dest)
    }
    $moved.Add($d); $count++
    $p = $parent
    while ($p -and $p.Length -gt $Root.Length -and (Test-Path -LiteralPath $p) -and @(Get-ChildItem -LiteralPath $p -Force).Count -eq 0) {
      Remove-Item -LiteralPath $p -Force
      $p = Split-Path $p -Parent
    }
  }
  return $count
}

function Rename-Items([string]$Root, $R, $Log, [string[]]$Exclude = @()) {
  $all = Get-ProjPaths $Root -IncludeDirs
  $items = New-Object System.Collections.Generic.List[object]
  foreach ($p in $all[0]) { if ($Exclude -contains $p) { continue }; $items.Add(@{ Path = $p; IsDir = $false }) }
  foreach ($p in $all[1]) { $items.Add(@{ Path = $p; IsDir = $true }) }
  $plan = New-Object System.Collections.Generic.List[object]
  foreach ($it in $items) {
    $name = Split-Path $it.Path -Leaf
    $new = Apply-Rules $name $R $null
    if ($new -cne $name) {
      $depth = ($it.Path.ToCharArray() | Where-Object { $_ -eq "\" }).Count
      $plan.Add(@{ Path = $it.Path; NewName = $new; Depth = $depth })
    }
  }
  $sorted = @($plan | Sort-Object { $_.Depth } -Descending)
  $count = 0
  foreach ($it in $sorted) {
    $target = Join-Path (Split-Path $it.Path -Parent) $it.NewName
    if (Test-Path -LiteralPath $target) { & $Log ("[警告] 重命名目标已存在，跳过：{0}" -f $target); continue }
    Rename-Item -LiteralPath $it.Path -NewName $it.NewName
    & $Log ("[重命名] {0}  ->  {1}" -f (Split-Path $it.Path -Leaf), $it.NewName)
    $count++
  }
  return $count
}

function New-WritableDir([string[]]$Candidates) {
  foreach ($c in $Candidates) {
    if ([string]::IsNullOrWhiteSpace($c)) { continue }
    try {
      if (-not (Test-Path -LiteralPath $c)) { New-Item -ItemType Directory -Path $c -Force -ErrorAction Stop | Out-Null }
      $probe = Join-Path $c ("probe_" + [guid]::NewGuid().ToString("N") + ".tmp")
      [System.IO.File]::WriteAllText($probe, "ok")
      Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
      return $c
    } catch { }
  }
  return $null
}

function Get-RebrandWorkDir([string]$Root) {
  # Reuse the launcher's per-run work directory when available; otherwise find a writable one.
  if ($script:RebrandWorkDir) { return $script:RebrandWorkDir }
  $envWork = $env:REBRAND_WORKDIR
  if ($envWork -and (Test-Path -LiteralPath $envWork)) {
    $p = Join-Path $envWork ("probe_" + [guid]::NewGuid().ToString("N") + ".tmp")
    try { [System.IO.File]::WriteAllText($p, "ok"); Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; $script:RebrandWorkDir = $envWork; return $envWork } catch { }
  }
  $tag = Get-Date -Format "yyyyMMdd_HHmmss"
  $cands = @()
  if ($env:TEMP) { $cands += (Join-Path $env:TEMP ("rebrand_work_" + $tag)) }
  if ($env:LOCALAPPDATA) { $cands += (Join-Path (Join-Path $env:LOCALAPPDATA "RebrandTool") ("work_" + $tag)) }
  $cands += (Join-Path (Join-Path $Root ".rebrand_tmp") ("work_" + $tag))
  $script:RebrandWorkDir = New-WritableDir $cands
  return $script:RebrandWorkDir
}

function Backup-Project([string]$Root, $Log) {
  $ts = Get-Date -Format "yyyyMMdd_HHmmss"
  $name = Split-Path $Root -Leaf
  $parent = Split-Path $Root -Parent
  $zip = Join-Path $parent ($name + "_backup_" + $ts + ".zip")
  $workDirB = Get-RebrandWorkDir $Root
  if (-not $workDirB) { throw "备份失败：找不到可写的临时目录（TEMP / LocalAppData / 项目 .rebrand_tmp 都不可写），已中止修改。" }
  $stage = Join-Path $workDirB ("rebrand_backup_" + $ts)
  & $Log ("[备份] 正在备份到 {0}（自动排除 .git/target/node_modules 等）..." -f $zip)
    # .rebrand_tmp must always be excluded: when TEMP is not writable the work dir (and backup stage) lives there.
  $roboArgs = @($Root, $stage, "/E", "/XD", ".git", ".svn", "target", "node_modules", ".idea", "dist", "build", "out", "bin", "logs", ".rebrand_tmp", "/NFL", "/NDL", "/NJH", "/NP", "/R:1", "/W:1")
  $roboOut = @(& robocopy.exe @roboArgs 2>&1 | ForEach-Object { $_.ToString() })
  $roboCode = $LASTEXITCODE
  if ($null -ne $roboCode -and $roboCode -ge 8) {
    $tail = @($roboOut | Where-Object { $_ -match "\S" } | Select-Object -Last 8) -join " | "
    & $Log ("[错误] robocopy 输出：" + $tail)
    throw ("robocopy 备份失败，退出码 {0}，已中止修改。" -f $roboCode)
  }
  if (-not (Test-Path -LiteralPath $stage) -or @(Get-ChildItem -LiteralPath $stage -Recurse -File -Force).Count -eq 0) { throw "备份失败：robocopy 未生成备份内容，已中止修改。" }
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip)
    Remove-Item -LiteralPath $stage -Recurse -Force
    $mb = [math]::Round((Get-Item -LiteralPath $zip).Length / 1MB, 2)
    & $Log ("[备份] 完成：{0}（{1} MB）" -f $zip, $mb)
  } catch {
    $fallback = Join-Path $parent ($name + "_backup_" + $ts)
    Move-Item -LiteralPath $stage -Destination $fallback
    & $Log ("[备份] 压缩失败，已改为文件夹备份：{0}" -f $fallback)
  }
  return $zip
}

# ============================ 主流程 ============================

function Invoke-Rebrand($cfg, $Log) {
  $root = $cfg.Root
  if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw ("项目目录不存在：{0}" -f $root) }
  if ($root.TrimEnd("\") -match "^[A-Za-z]:$") { throw "项目根目录不能是磁盘根目录。" }
  Validate-Config $cfg $Log | Out-Null
  $R = Build-Rules $cfg $Log
  & $Log ("========== 扫描项目：{0} ==========" -f $root)
  foreach ($rule in $R.Rules) { & $Log ("[规则] {0}：{1}  ->  {2}" -f $rule.Kind, $rule.Old, $rule.New) }
  $all = Get-ProjPaths $root
  $selfPaths = @($PSCommandPath, (Join-Path $root "一键项目改名.bat"), (Join-Path $root "使用说明.txt"), (Join-Path $root "项目改名工具.exe")) | Where-Object { $_ }
  $files = @($all[0] | Where-Object { $selfPaths -notcontains $_ })
  & $Log ("[扫描] 共 {0} 个文本文件（已跳过二进制与 .git/target/node_modules 等目录）" -f $files.Count)
  $counter = New-Object System.Collections.Hashtable
  $changed = New-Object System.Collections.Generic.List[object]
  $i = 0
  foreach ($f in $files) {
    $i++
    if ($i % 100 -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
    try { $t = Read-ProjText $f } catch { & $Log ("[警告] 读取失败，跳过：{0}（{1}）" -f $f, $_.Exception.Message); continue }
    $before = $t.Text
    $after = Apply-Rules $before $R $counter
    if ($after -cne $before) { $changed.Add(@{ Path = $f; Text = $after; Enc = $t.Enc }) }
  }
  $total = 0; foreach ($v in $counter.Values) { $total += $v }
  foreach ($rule in $R.Rules) {
    $c = 0; if ($counter.ContainsKey($rule.Old)) { $c = $counter[$rule.Old] }
    & $Log ("[统计] {0} -> {1} ：{2} 处" -f $rule.Old, $rule.New, $c)
  }
  & $Log ("[结果] 需要修改 {0} 个文件，共 {1} 处替换。" -f $changed.Count, $total)
  $show = $changed.Count; if ($show -gt 60) { $show = 60 }
  for ($k = 0; $k -lt $show; $k++) { & $Log ("    " + $changed[$k].Path.Substring($root.Length).TrimStart("\")) }
  if ($changed.Count -gt 60) { & $Log ("    ...（其余 {0} 个文件省略）" -f ($changed.Count - 60)) }
  $pkgDirs = @()
  if ($cfg.OldPackage -and $cfg.NewPackage) {
    $pkgDirs = Get-PackageDirs $root $cfg.OldPackage
    & $Log ("[目录] 需要移动的包目录 {0} 个：" -f $pkgDirs.Count)
    foreach ($d in $pkgDirs) { & $Log ("    " + $d.Substring($root.Length).TrimStart("\")) }
  }
  if ($cfg.RenameFiles) {
    $rc = 0
    foreach ($p in ($files + $all[1])) { if ($selfPaths -contains $p) { continue }; $n = Split-Path $p -Leaf; if ((Apply-Rules $n $R $null) -cne $n) { $rc++ } }
    & $Log ("[重命名] 名称含关键字、需要重命名的文件/目录约 {0} 个（含包目录移动后的联动）。" -f $rc)
  }
  $rootRename = ($cfg.NewRootName -and $cfg.NewRootName -ne (Split-Path $root -Leaf))
  if ($rootRename) { & $Log ("[根目录] {0}  ->  {1}（关闭本工具后由启动器完成）" -f (Split-Path $root -Leaf), $cfg.NewRootName) }
  if ($cfg.RemoveGit)    { & $Log "[清理] 将删除 .git（不可恢复，彻底脱离原开源仓库历史）" }
  if ($cfg.RemoveGithub) { & $Log "[清理] 将删除 .github（原项目的 CI/模板等）" }
  if ($cfg.WhatIf) { & $Log "[预览] 以上仅为预览，未修改任何文件。"; return 0 }
  $backupPath = $null
  if ($cfg.Backup) { $backupPath = Backup-Project $root $Log }
  $done = 0
  foreach ($c in $changed) {
    [System.IO.File]::WriteAllText($c.Path, $c.Text, $c.Enc)
    $done++
    if ($done % 50 -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
  }
  & $Log ("[完成] 已修改 {0} 个文件内容。" -f $done)
  $moved = 0
  if ($cfg.OldPackage -and $cfg.NewPackage) { $moved = Move-PackageDirs $root $cfg $R $Log }
  $renamed = 0
  if ($cfg.RenameFiles) { $renamed = Rename-Items $root $R $Log $selfPaths }
  if ($cfg.RemoveGit) {
    $g = Join-Path $root ".git"
    if (Test-Path -LiteralPath $g) { Remove-Item -LiteralPath $g -Recurse -Force; & $Log "[清理] 已删除 .git" }
  }
  if ($cfg.RemoveGithub) {
    $g = Join-Path $root ".github"
    if (Test-Path -LiteralPath $g) { Remove-Item -LiteralPath $g -Recurse -Force; & $Log "[清理] 已删除 .github" }
  }
  & $Log "==================== 修改完成 ===================="
  & $Log ("文件修改 {0} 个 | 替换 {1} 处 | 包目录移动 {2} 个 | 文件/目录重命名 {3} 个" -f $done, $total, $moved, $renamed)
  if ($backupPath) { & $Log ("备份位置：{0}" -f $backupPath) }
  & $Log "建议后续：1) 关闭并重新用 IDE 打开项目，重新导入 Maven；2) 执行 mvn clean compile 验证；3) 检查 banner.txt、README、LICENSE、前端 .env 等是否还需手动调整；4) 数据库脚本/定时任务 invokeTarget 中的类路径已随包名一起替换，导入数据库前请再核对。"
  if ($rootRename) {
    $parent = Split-Path $root -Parent
    $helperCands = @()
    if ($env:TEMP) { $helperCands += $env:TEMP }
    if ($env:LOCALAPPDATA) { $helperCands += (Join-Path $env:LOCALAPPDATA "RebrandTool") }
    $helperCands += $parent
    $helperDir = New-WritableDir $helperCands
    if (-not $helperDir) {
      & $Log "[警告] 找不到可写目录保存根目录改名助手，根目录未自动改名。请手动将项目文件夹改名。"
      return 0
    }
    $tmp = Join-Path $helperDir "rebrand_newname.txt"
    [System.IO.File]::WriteAllText($tmp, $cfg.NewRootName, [System.Text.Encoding]::Default)
    $helper = Join-Path $helperDir "rebrand_finish.bat"
    $hlines = @(
      '@echo off',
      'setlocal EnableExtensions EnableDelayedExpansion',
      'title Root folder rename',
      ('set /p NEWNAME=<"{0}"' -f $tmp),
      ('del "{0}" >nul 2>nul' -f $tmp),
      ('cd /d "{0}"' -f $parent),
      'set /a TRIES=0',
      ':retry',
      ('ren "{0}" "!NEWNAME!"' -f $root),
      'if not errorlevel 1 goto ok',
      'set /a TRIES+=1',
      'if !TRIES! lss 3 (',
      '  echo [WARN] Rename failed, retrying in 2s. Close IDE/explorer windows using the folder.',
      '  timeout /t 2 /nobreak >nul',
      '  goto retry',
      ')',
      'echo [WARN] Root folder rename FAILED. Please rename it manually to: !NEWNAME!',
      'goto end',
      ':ok',
      'echo [OK] Root folder renamed to: !NEWNAME!',
      ('echo      New path: {0}!NEWNAME!' -f $parent),
      ':end',
      'echo.',
      'if not defined REBRAND_NOPAUSE pause',
      'del "%~f0" >nul 2>nul & exit /b 0'
    )
    [System.IO.File]::WriteAllLines($helper, $hlines, [System.Text.Encoding]::Default)
    & $Log ("[根目录] 关闭本窗口后，根目录将自动重命名为：{0}" -f $cfg.NewRootName)
    & $Log "[根目录] 若重命名失败，请先关闭占用该目录的 IDE/终端/资源管理器窗口，再手动重命名。"
    return 10
  }
  return 0
}

# ============================ 图形界面 ============================

function New-RebrandForm([string]$Root) {
  $script:Root = $Root
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing
  [System.Windows.Forms.Application]::EnableVisualStyles()
  $script:form = New-Object System.Windows.Forms.Form
  $form.Text = "Java/Maven 项目一键改名工具  -  " + $Root
  $form.Size = New-Object System.Drawing.Size(880, 900)
  $form.MinimumSize = New-Object System.Drawing.Size(880, 760)
  $form.StartPosition = "CenterScreen"
  $form.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
  $form.KeyPreview = $true

  $tip = New-Object System.Windows.Forms.Label
  $tip.Text = "把开源项目变成自己的项目：包名 / 类名前缀 / 项目标识 / 作者 / 公司品牌 一次改完。先[扫描预览]，确认无误再[开始修改]。修改前建议关闭 IDE。"
  $tip.Location = New-Object System.Drawing.Point(12, 10)
  $tip.Size = New-Object System.Drawing.Size(840, 34)
  $form.Controls.Add($tip)

  $gb = New-Object System.Windows.Forms.GroupBox
  $gb.Text = "替换规则（留空 = 不改该项；区分大小写）"
  $gb.Location = New-Object System.Drawing.Point(12, 48)
  $gb.Size = New-Object System.Drawing.Size(840, 214)
  $form.Controls.Add($gb)

  $script:inputs = @{}
  $y = 26
  $rows = @(
    @{ Key = "Package";     Label = "包名";           OldHint = "如 com.ruoyi";  NewHint = "如 com.liu" },
    @{ Key = "ClassPrefix"; Label = "类名前缀";       OldHint = "如 RuoYi";      NewHint = "如 Liu（RuoYiApplication→LiuApplication）" },
    @{ Key = "Keyword";     Label = "项目标识(小写)"; OldHint = "如 ruoyi";      NewHint = "如 liu-plus（artifactId/模块目录/配置等）" },
    @{ Key = "Author";      Label = "作者";           OldHint = "如 zhangsan";   NewHint = "如 lisi（@author 等所有出现处）" },
    @{ Key = "Company";     Label = "公司/品牌";      OldHint = "如 若依";       NewHint = "如 某某科技（版权/品牌文字）" }
  )
  $script:tt = New-Object System.Windows.Forms.ToolTip
  foreach ($r in $rows) {
    $lb = New-Object System.Windows.Forms.Label
    $lb.Text = $r.Label
    $lb.Location = New-Object System.Drawing.Point(14, $y)
    $lb.Size = New-Object System.Drawing.Size(120, 22)
    $gb.Controls.Add($lb)
    $ob = New-Object System.Windows.Forms.TextBox
    $ob.Location = New-Object System.Drawing.Point(140, ($y - 3))
    $ob.Size = New-Object System.Drawing.Size(230, 24)
    try { $ob.PlaceholderText = $r.OldHint } catch { $script:tt.SetToolTip($ob, $r.OldHint) }
    $gb.Controls.Add($ob)
    $ar = New-Object System.Windows.Forms.Label
    $ar.Text = "→"
    $ar.Location = New-Object System.Drawing.Point(376, $y)
    $ar.Size = New-Object System.Drawing.Size(22, 22)
    $gb.Controls.Add($ar)
    $nb = New-Object System.Windows.Forms.TextBox
    $nb.Location = New-Object System.Drawing.Point(400, ($y - 3))
    $nb.Size = New-Object System.Drawing.Size(420, 24)
    try { $nb.PlaceholderText = $r.NewHint } catch { $script:tt.SetToolTip($nb, $r.NewHint) }
    $gb.Controls.Add($nb)
    $script:inputs[$r.Key + "Old"] = $ob
    $script:inputs[$r.Key + "New"] = $nb
    $y += 36
  }

  $lbRoot = New-Object System.Windows.Forms.Label
  $lbRoot.Text = "新根目录名"
  $lbRoot.Location = New-Object System.Drawing.Point(14, 272)
  $lbRoot.Size = New-Object System.Drawing.Size(120, 22)
  $form.Controls.Add($lbRoot)
  $script:tbRoot = New-Object System.Windows.Forms.TextBox
  $tbRoot.Location = New-Object System.Drawing.Point(140, 269)
  $tbRoot.Size = New-Object System.Drawing.Size(230, 24)
  $tbRoot.Text = (Split-Path $Root -Leaf)
  $form.Controls.Add($tbRoot)
  $lbRootHint = New-Object System.Windows.Forms.Label
  $lbRootHint.Text = "保持不变 = 不改根目录；改名在关闭本窗口后自动执行"
  $lbRootHint.Location = New-Object System.Drawing.Point(380, 272)
  $lbRootHint.Size = New-Object System.Drawing.Size(470, 22)
  $form.Controls.Add($lbRootHint)

  $lbCustom = New-Object System.Windows.Forms.Label
  $lbCustom.Text = "自定义替换（每行一条：旧内容=新内容，例如：若依=流科技）"
  $lbCustom.Location = New-Object System.Drawing.Point(14, 302)
  $lbCustom.Size = New-Object System.Drawing.Size(600, 20)
  $form.Controls.Add($lbCustom)
  $script:tbCustom = New-Object System.Windows.Forms.TextBox
  $tbCustom.Multiline = $true
  $tbCustom.ScrollBars = "Vertical"
  $tbCustom.Location = New-Object System.Drawing.Point(14, 324)
  $tbCustom.Size = New-Object System.Drawing.Size(840, 64)
  $tbCustom.Anchor = "Top,Left,Right"
  $form.Controls.Add($tbCustom)

  $script:cbBackup = New-Object System.Windows.Forms.CheckBox
  $cbBackup.Text = "修改前备份(zip)"
  $cbBackup.Checked = $true
  $cbBackup.Location = New-Object System.Drawing.Point(14, 398)
  $cbBackup.Size = New-Object System.Drawing.Size(150, 24)
  $form.Controls.Add($cbBackup)
  $script:cbRename = New-Object System.Windows.Forms.CheckBox
  $cbRename.Text = "重命名相关文件/目录"
  $cbRename.Checked = $true
  $cbRename.Location = New-Object System.Drawing.Point(170, 398)
  $cbRename.Size = New-Object System.Drawing.Size(180, 24)
  $form.Controls.Add($cbRename)
  $script:cbGit = New-Object System.Windows.Forms.CheckBox
  $cbGit.Text = "删除 .git（脱离原仓库）"
  $cbGit.Location = New-Object System.Drawing.Point(356, 398)
  $cbGit.Size = New-Object System.Drawing.Size(200, 24)
  $form.Controls.Add($cbGit)
  $script:cbGithub = New-Object System.Windows.Forms.CheckBox
  $cbGithub.Text = "删除 .github"
  $cbGithub.Location = New-Object System.Drawing.Point(562, 398)
  $cbGithub.Size = New-Object System.Drawing.Size(130, 24)
  $form.Controls.Add($cbGithub)

  $script:btnScan = New-Object System.Windows.Forms.Button
  $btnScan.Text = "扫描预览"
  $btnScan.Location = New-Object System.Drawing.Point(14, 430)
  $btnScan.Size = New-Object System.Drawing.Size(130, 34)
  $form.Controls.Add($btnScan)
  $script:btnRun = New-Object System.Windows.Forms.Button
  $btnRun.Text = "开始修改"
  $btnRun.Location = New-Object System.Drawing.Point(156, 430)
  $btnRun.Size = New-Object System.Drawing.Size(130, 34)
  $btnRun.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
  $btnRun.ForeColor = [System.Drawing.Color]::White
  $form.Controls.Add($btnRun)
  $script:btnOpen = New-Object System.Windows.Forms.Button
  $btnOpen.Text = "打开项目目录"
  $btnOpen.Location = New-Object System.Drawing.Point(298, 430)
  $btnOpen.Size = New-Object System.Drawing.Size(130, 34)
  $form.Controls.Add($btnOpen)
  $form.AcceptButton = $btnScan

  $script:log = New-Object System.Windows.Forms.TextBox
  $log.Multiline = $true
  $log.ReadOnly = $true
  $log.ScrollBars = "Vertical"
  $log.WordWrap = $false
  $log.Location = New-Object System.Drawing.Point(14, 476)
  $log.Size = New-Object System.Drawing.Size(840, 340)
  $log.Anchor = "Top,Bottom,Left,Right"
  $log.Font = New-Object System.Drawing.Font("Consolas", 9)
  $log.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
  $form.Controls.Add($log)

  $script:logFn = {
    param([string]$m)
    $script:log.AppendText($m + [Environment]::NewLine)
    [System.Windows.Forms.Application]::DoEvents()
  }

  # ---- 自动探测：包名 / 作者 / 类名前缀 / 项目标识 ----
  try {
    $pom = Join-Path $Root "pom.xml"
    if (Test-Path -LiteralPath $pom) {
      $pt = (Read-ProjText $pom).Text
      $m = [regex]::Match($pt, "<groupId>([^<]+)</groupId>")
      if ($m.Success -and $m.Groups[1].Value.Contains(".")) { $script:inputs["PackageOld"].Text = $m.Groups[1].Value.Trim() }
    }
    $cap = Get-ProjPaths $Root -Cap 6000
    $authors = New-Object System.Collections.Hashtable
    $prefixCounts = New-Object System.Collections.Hashtable
    $di = 0
    foreach ($f in $cap[0]) {
      if ($f -notmatch "\.java$") { continue }
      $fn = Split-Path $f -Leaf
      if ($fn -match "^([A-Z][A-Za-z0-9]*)Application\.java$") {
        $pfx = $Matches[1]
        if ($prefixCounts.ContainsKey($pfx)) { $prefixCounts[$pfx]++ } else { $prefixCounts[$pfx] = 1 }
      }
      try { $txt = (Read-ProjText $f).Text } catch { continue }
      foreach ($am in [regex]::Matches($txt, "@author\s+([^\s<>*]+)")) {
        $a = $am.Groups[1].Value.Trim()
        if ($a) { if ($authors.ContainsKey($a)) { $authors[$a]++ } else { $authors[$a] = 1 } }
      }
      $di++
      if ($di % 200 -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
    }
    if ($authors.Count -gt 0) {
      $top = $authors.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
      $script:inputs["AuthorOld"].Text = $top.Key
    }
    $prefix = $null
    if ($prefixCounts.Count -eq 1) { $prefix = @($prefixCounts.Keys)[0] }
    elseif ($prefixCounts.Count -gt 1) {
      $totalApp = 0; foreach ($v in $prefixCounts.Values) { $totalApp += $v }
      $topP = $prefixCounts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
      if ($topP.Value * 3 -ge $totalApp * 2) { $prefix = $topP.Key }
    }
    if ($prefix) { $script:inputs["ClassPrefixOld"].Text = $prefix }
    $rn = Split-Path $Root -Leaf
    $kw = $rn.ToLowerInvariant()
    if ($kw.Contains("-")) { $kw = $kw.Split("-")[0] }
    $script:inputs["KeywordOld"].Text = $kw
    & $logFn ("[自动识别] 包名={0}  作者={1}  类名前缀={2}  项目标识={3}（均可手动修改）" -f $script:inputs["PackageOld"].Text, $script:inputs["AuthorOld"].Text, $script:inputs["ClassPrefixOld"].Text, $script:inputs["KeywordOld"].Text)
    if (-not $prefix -and $prefixCounts.Count -gt 1) {
      $eg = (@($prefixCounts.Keys) | Select-Object -First 4) -join "、"
      & $logFn ("[提示] 存在多个不同的启动类前缀（{0} 等），无法确定统一前缀，类名前缀已留空；如需要请手动填写。" -f $eg)
    }
  } catch { & $logFn ("[提示] 自动识别失败：{0}" -f $_.Exception.Message) }
  & $logFn "填写完成后：先点[扫描预览]查看将要修改的内容，再点[开始修改]。"

  $script:readCfg = {
    $pairs = @($tbCustom.Text -split "`r?`n" | Where-Object { $_.Trim() -ne "" })
    return @{
      Root = $script:Root
      OldPackage = $script:inputs["PackageOld"].Text.Trim();     NewPackage = $script:inputs["PackageNew"].Text.Trim()
      OldClassPrefix = $script:inputs["ClassPrefixOld"].Text.Trim(); NewClassPrefix = $script:inputs["ClassPrefixNew"].Text.Trim()
      OldKeyword = $script:inputs["KeywordOld"].Text.Trim();     NewKeyword = $script:inputs["KeywordNew"].Text.Trim()
      OldAuthor = $script:inputs["AuthorOld"].Text.Trim();       NewAuthor = $script:inputs["AuthorNew"].Text.Trim()
      OldCompany = $script:inputs["CompanyOld"].Text.Trim();     NewCompany = $script:inputs["CompanyNew"].Text.Trim()
      NewRootName = $tbRoot.Text.Trim()
      CustomPairs = $pairs
      RenameFiles = $cbRename.Checked
      Backup = $cbBackup.Checked
      RemoveGit = $cbGit.Checked
      RemoveGithub = $cbGithub.Checked
      WhatIf = $false
    }
  }

  $btnScan.Add_Click({
    $btnScan.Enabled = $false; $btnRun.Enabled = $false
    try {
      $cfg = & $readCfg
      $cfg.WhatIf = $true
      Invoke-Rebrand $cfg $logFn | Out-Null
    } catch { & $logFn ("[错误] {0}" -f $_.Exception.Message) }
    finally { $btnScan.Enabled = $true; $btnRun.Enabled = $true }
  })

  $btnRun.Add_Click({
    $cfg = $null
    try { $cfg = & $readCfg; Validate-Config $cfg $logFn | Out-Null }
    catch { & $logFn ("[错误] {0}" -f $_.Exception.Message); return }
    $msg = "确定要开始修改吗？" + [Environment]::NewLine + [Environment]::NewLine
    $msg += "项目：" + $script:Root + [Environment]::NewLine
    if ($cfg.Backup) { $msg += "将先在项目旁边生成 zip 备份。" + [Environment]::NewLine } else { $msg += "注意：未勾选备份！" + [Environment]::NewLine }
    if ($cfg.RemoveGit) { $msg += "将删除 .git，原仓库历史不可恢复！" + [Environment]::NewLine }
    $msg += [Environment]::NewLine + "建议先关闭正在占用本项目的 IDE / 终端。"
    $ans = [System.Windows.Forms.MessageBox]::Show($form, $msg, "确认修改", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $btnScan.Enabled = $false; $btnRun.Enabled = $false
    try {
      $code = Invoke-Rebrand $cfg $logFn
      if ($code -eq 10) { $script:RootRenamePending = $true }
      [System.Windows.Forms.MessageBox]::Show($form, "修改完成，详情见日志。", "完成", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    } catch {
      & $logFn ("[错误] {0}" -f $_.Exception.Message)
      [System.Windows.Forms.MessageBox]::Show($form, ("执行失败：{0}" -f $_.Exception.Message), "错误", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
    finally { $btnScan.Enabled = $true; $btnRun.Enabled = $true }
  })

  $btnOpen.Add_Click({ Start-Process explorer.exe -ArgumentList $script:Root })

  return $form
}

# ============================ 入口 ============================

if ($SelfTest) {
  $f = New-RebrandForm $ProjectRoot
  $n = $f.Controls.Count
  $f.Dispose()
  Write-Host ("SELFTEST OK controls={0}" -f $n)
  exit 0
}

if ($Cli) {
  $cfg = @{
    Root = $ProjectRoot
    OldPackage = $OldPackage; NewPackage = $NewPackage
    OldClassPrefix = $OldClassPrefix; NewClassPrefix = $NewClassPrefix
    OldKeyword = $OldKeyword; NewKeyword = $NewKeyword
    OldAuthor = $OldAuthor; NewAuthor = $NewAuthor
    OldCompany = $OldCompany; NewCompany = $NewCompany
    NewRootName = $NewRootName
    CustomPairs = @($CustomPairs)
    RenameFiles = (-not $NoRenameFiles)
    Backup = (-not $NoBackup)
    RemoveGit = [bool]$RemoveGit
    RemoveGithub = [bool]$RemoveGithub
    WhatIf = [bool]$WhatIf
  }
  $log = New-Logger $null
  try { $code = Invoke-Rebrand $cfg $log; exit $code }
  catch { Write-Host ("[错误] {0}" -f $_.Exception.Message); Write-Host $_.ScriptStackTrace; exit 2 }
}

$form = New-RebrandForm $ProjectRoot
[void]$form.ShowDialog()
$form.Dispose()
if ($script:RootRenamePending) { exit 10 }
exit 0
