<#
.SYNOPSIS
    Installs FlareUIDev (built from this clone) and FlareUIPlus (the FlareUIPlus folder of this clone) into
    the game's AddOns folder.

.DESCRIPTION
    FlareUIDev is a renamed copy of this working tree that can sit next to the CurseForge-managed FlareUI:
    folder and TOC renamed, Interface\AddOns\FlareUI\ paths rewritten, saved variables renamed
    (FlareUI2_DB -> FlareUIDev2_DB, FlareUI_DB -> FlareUIDev_DB), Curse and Wago IDs dropped, titled
    "FlareUI Dev". Files listed under "ignore:" in .pkgmeta and dotfiles are left out, as in a release.
    Only one of FlareUI / FlareUIDev may be enabled in game at a time (the globals are the same).

    The script never writes to AddOns\FlareUI: it only mirrors into AddOns\FlareUIDev and AddOns\FlareUIPlus.
    Running it twice in a row changes nothing the second time.

.PARAMETER AddOnsPath
    The AddOns folder. Overrides the remembered folder and the search.

.PARAMETER PlusPath
    The FlareUIPlus addon folder. Default: FlareUIPlus\ in this clone (plus), else a FlareUIPlus clone next to
    this one; skipped if there is neither. Its tests, build.sh, dist and dotfiles are left out.

.PARAMETER DryRun
    Show what would change in AddOns without changing it.

.PARAMETER SkipDev
    Don't install FlareUIDev.

.PARAMETER SkipPlus
    Don't install FlareUIPlus.

.PARAMETER BuildTo
    Don't install: build FlareUI (this tree as it is, as a release packages it), FlareUIDev and FlareUIPlus into
    <BuildTo>\FlareUI, <BuildTo>\FlareUIDev and <BuildTo>\FlareUIPlus, check them and stop. No AddOns folder needed; it also runs
    under pwsh on Linux (the sync-upstream workflow zips them).

.EXAMPLE
    ./tools/install.ps1 -DryRun

.EXAMPLE
    ./tools/install.ps1 -SkipDev
#>
[CmdletBinding()]
param(
    [string]$AddOnsPath,
    [string]$PlusPath,
    [switch]$DryRun,
    [switch]$SkipDev,
    [switch]$SkipPlus,
    [string]$BuildTo
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not (Test-Path -LiteralPath (Join-Path $Repo 'FlareUI.toc'))) { throw "FlareUI.toc not found in $Repo" }

# Latin-1 maps every byte to one char and back, so files round-trip byte for byte (line endings, BOMs and
# UTF-8 text included) while the ASCII patterns below still match.
$Bytes = [Text.Encoding]::GetEncoding(28591)
$Summary = New-Object System.Collections.Generic.List[string]
$Problems = 0

function Say([string]$msg) { Write-Host $msg }
function Warn([string]$msg) { Write-Host "WARNING: $msg" -ForegroundColor Yellow }
function Bad([string]$msg) { Write-Host "FAILED: $msg" -ForegroundColor Red; $script:Problems++ }

# ---------------------------------------------------------------------------------------------- AddOns folder

function Get-SavedPathFile {
    $p = (& git -C $Repo rev-parse --git-path flareui-install-addons.txt 2>$null)
    if ($LASTEXITCODE -or -not $p) { return $null }
    if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $Repo $p }
    return $p   # inside .git: never tracked, never committed
}

function Find-AddOns {
    if ($AddOnsPath) {
        if (-not (Test-Path -LiteralPath $AddOnsPath -PathType Container)) { throw "-AddOnsPath not found: $AddOnsPath" }
        return @{ Path = (Resolve-Path -LiteralPath $AddOnsPath).Path; From = '-AddOnsPath' }
    }

    $saved = Get-SavedPathFile
    if ($saved -and (Test-Path -LiteralPath $saved)) {
        $p = (Get-Content -LiteralPath $saved -TotalCount 1).Trim()
        if ($p -and (Test-Path -LiteralPath $p -PathType Container)) { return @{ Path = $p; From = "remembered ($saved)" } }
        Warn "the remembered folder no longer exists: $p"
    }

    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\World of Warcraft',
                     'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\World of Warcraft') {
        $loc = Get-ItemProperty -LiteralPath $key -Name InstallLocation -ErrorAction SilentlyContinue
        if ($loc -and $loc.InstallLocation) { $roots.Add($loc.InstallLocation.TrimEnd('\')) }
    }
    if (${env:ProgramFiles(x86)}) { $roots.Add((Join-Path ${env:ProgramFiles(x86)} 'World of Warcraft')) }
    if ($env:ProgramFiles) { $roots.Add((Join-Path $env:ProgramFiles 'World of Warcraft')) }
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        foreach ($sub in 'World of Warcraft', 'Games\World of Warcraft', 'Program Files (x86)\World of Warcraft', 'Program Files\World of Warcraft') {
            $roots.Add((Join-Path $d.Root $sub))
        }
    }
    foreach ($root in ($roots | Select-Object -Unique)) {
        foreach ($flavour in '_forever_', '_classic_beta_', 'forever') {
            $p = Join-Path $root "$flavour\Interface\AddOns"
            if (Test-Path -LiteralPath $p -PathType Container) { return @{ Path = $p; From = 'found' } }
        }
    }

    Say 'The Forever AddOns folder was not found in the usual places.'
    try { $p = Read-Host 'Full path of ...\World of Warcraft\_forever_\Interface\AddOns' }
    catch { throw 'AddOns folder not found and no way to ask. Pass -AddOnsPath.' }
    $p = $p.Trim().Trim('"')
    if (-not $p -or -not (Test-Path -LiteralPath $p -PathType Container)) { throw "Not a folder: $p" }
    $p = (Resolve-Path -LiteralPath $p).Path
    if ($saved -and -not $DryRun) {
        [IO.File]::WriteAllText($saved, $p)
        Say "Remembered in $saved (delete that file to be asked again)."
    }
    return @{ Path = $p; From = 'asked' }
}

# Every write into AddOns goes through here: only FlareUIDev and FlareUIPlus, directly under AddOns.
function Get-Target([string]$addOns, [string]$name) {
    if ($name -cne 'FlareUIDev' -and $name -cne 'FlareUIPlus') { throw "refusing to write to AddOns\$name" }
    $t = [IO.Path]::GetFullPath((Join-Path $addOns $name))
    if ([IO.Path]::GetFileName($t) -eq 'FlareUI' -or
        [IO.Path]::GetFullPath((Split-Path $t -Parent)) -ne [IO.Path]::GetFullPath($addOns)) {
        throw "refusing to write to $t"
    }
    return $t
}

# ---------------------------------------------------------------------------------------------- tools

function Find-LuaJIT {
    $c = Get-Command luajit -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    if (Get-Command mise -ErrorAction SilentlyContinue) {
        $p = (& mise -C $Repo which luajit 2>$null)
        if (-not $LASTEXITCODE -and $p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return $null
}

function Test-GameRunning([string]$addOns) {
    # AddOns -> Interface -> _forever_ -> World of Warcraft
    $root = Split-Path (Split-Path (Split-Path $addOns -Parent) -Parent) -Parent
    $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $path = $null
        try { $path = $_.Path } catch { }
        $path -and $path.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)
    })
    if ($procs.Count) {
        Warn ("the game seems to be running ({0}). Lua changes need a /reload; TOC changes need a restart." -f
            (($procs | ForEach-Object { $_.ProcessName } | Select-Object -Unique) -join ', '))
    }
}

# robocopy wrapper: mirrors $src into $dst and reports the files it changed (or would change with -DryRun).
function Show-Changes([string[]]$files, [string]$dst) {
    $verb = if ($DryRun) { 'would change' } else { 'changed' }
    $counts = ($files | ForEach-Object { ($_ -split ':')[0] } | Group-Object | Sort-Object Name |
        ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', '
    $line = if ($files.Count) { "$($files.Count) file(s) $verb ($counts)" } else { 'already up to date' }
    Say "  $line in $dst"
    # deletions first: they are the ones worth seeing
    $sorted = @($files | Sort-Object { if ($_ -like 'delete:*') { 0 } else { 1 } })
    $sorted | Select-Object -First 15 | ForEach-Object { Say "    $_" }
    if ($sorted.Count -gt 15) { Say "    ... and $($sorted.Count - 15) more" }
    return "$((Split-Path $dst -Leaf)): $line"
}

function Invoke-Mirror([string]$src, [string]$dst, [string[]]$extra) {
    $rcArgs = @($src, $dst, '/MIR', '/R:1', '/W:1', '/NJH', '/NJS', '/NP', '/NDL', '/FP', '/NS', '/NC') + $extra
    # list first (/L), so each file can be classed before anything moves; robocopy's own labels are localised
    $out = & robocopy @($rcArgs + '/L')
    $code = $LASTEXITCODE
    if ($code -ge 8) { $out | ForEach-Object { Say "  $_" }; throw "robocopy failed (exit $code) listing $dst" }
    $files = @($out | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object {
        $path = $_; $rel = $null
        foreach ($base in $src, $dst) {
            if ($path.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) { $rel = $path.Substring($base.Length + 1) }
        }
        if (-not $rel) { return $path }
        $inSrc = Test-Path -LiteralPath (Join-Path $src $rel)
        $inDst = Test-Path -LiteralPath (Join-Path $dst $rel)
        $kind = if (-not $inSrc) { 'delete' } elseif (-not $inDst) { 'new' } else { 'update' }
        "${kind}: $rel"
    })
    if (-not $DryRun -and $files.Count) {
        $out = & robocopy @rcArgs
        $code = $LASTEXITCODE
        if ($code -ge 8) { $out | ForEach-Object { Say "  $_" }; throw "robocopy failed (exit $code) copying to $dst" }
    }
    return ,$files
}

# ---------------------------------------------------------------------------------------------- FlareUIDev build

function Get-PkgmetaIgnore {
    $list = New-Object System.Collections.Generic.List[string]
    $f = Join-Path $Repo '.pkgmeta'
    if (-not (Test-Path -LiteralPath $f)) { return ,$list }
    $in = $false
    foreach ($line in Get-Content -LiteralPath $f) {
        if ($line -match '^ignore:\s*$') { $in = $true; continue }
        if ($in) {
            if ($line -match '^\s+-\s*(.+?)\s*$') { $list.Add($Matches[1].Trim('"', "'").TrimEnd('/')) }
            elseif ($line -match '^\S') { $in = $false }
        }
    }
    return ,$list
}

function Convert-DevText([string]$text, [bool]$isToc) {
    $text = [regex]::Replace($text, '(AddOns[\\/]+)FlareUI(?=[\\/])', '${1}FlareUIDev')
    $text = $text.Replace('FlareUI2_DB', 'FlareUIDev2_DB').Replace('FlareUI_DB', 'FlareUIDev_DB')
    if ($isToc) {
        $text = [regex]::Replace($text, '(?m)^## Title:[^\r\n]*', '## Title: FlareUI Dev')
        $text = [regex]::Replace($text, '(?m)^## X-(Curse-Project-ID|Wago-ID):[^\n]*\n', '')
    }
    return $text
}

# $dev: the FlareUIDev copy (renamed and rewritten); otherwise the files as they are, as FlareUI
function Build-Dev([string]$stage, [bool]$dev = $true) {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory -Path $stage -Force | Out-Null

    $ignore = Get-PkgmetaIgnore
    # files of this fork that a release of upstream wouldn't have either (.pkgmeta stays upstream's)
    # FlareUIPlus/ is an addon of its own (Build-Plus)
    foreach ($i in 'CLAUDE.md', 'mise.toml', 'dist', 'FlareUIPlus') { $ignore.Add($i) }
    # tracked files plus new files not yet added (git's ignore rules apply), as they are in the working tree
    $raw = (& git -C $Repo -c core.quotepath=off ls-files -z --cached --others --exclude-standard) -join ''
    if ($LASTEXITCODE) { throw 'git ls-files failed' }
    $paths = $raw.Split([char]0, [StringSplitOptions]::RemoveEmptyEntries) | Select-Object -Unique

    $count = 0; $changed = 0
    foreach ($p in $paths) {
        if (($p -split '/') | Where-Object { $_.StartsWith('.') }) { continue }          # dotfiles and dot folders
        $skip = $false
        foreach ($i in $ignore) { if ($p -eq $i -or $p.StartsWith("$i/")) { $skip = $true; break } }
        if ($skip) { continue }
        $src = Join-Path $Repo $p
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }              # deleted, not staged

        $rel = if ($dev -and $p -eq 'FlareUI.toc') { 'FlareUIDev.toc' } else { $p }
        $dst = Join-Path $stage ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
        $dir = Split-Path $dst -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

        $ext = [IO.Path]::GetExtension($p).ToLowerInvariant()
        if ($dev -and ($ext -eq '.lua' -or $ext -eq '.toc' -or $ext -eq '.xml')) {
            $text = $Bytes.GetString([IO.File]::ReadAllBytes($src))
            $new = Convert-DevText $text ($ext -eq '.toc')
            if ($new -cne $text) { $changed++ }
            [IO.File]::WriteAllBytes($dst, $Bytes.GetBytes($new))
        } else {
            [IO.File]::Copy($src, $dst, $true)
        }
        # same timestamp as the source, so robocopy skips files that didn't change since the last install
        [IO.File]::SetLastWriteTimeUtc($dst, [IO.File]::GetLastWriteTimeUtc($src))
        $count++
    }
    Say "  built $count files ($changed rewritten) in $stage"
}

# ---------------------------------------------------------------------------------------------- FlareUIPlus build

# The FlareUIPlus folder: -PlusPath, else FlareUIPlus\ in this clone (plus), else a clone next to this one.
function Resolve-PlusPath {
    $p = $PlusPath
    if (-not $p) {
        foreach ($guess in (Join-Path $Repo 'FlareUIPlus'), (Join-Path (Split-Path $Repo -Parent) 'FlareUIPlus')) {
            if (Test-Path -LiteralPath (Join-Path $guess 'FlareUIPlus.toc')) { $p = $guess; break }
        }
        if (-not $p) { return $null }
    }
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { throw "-PlusPath not found: $p" }
    $p = (Resolve-Path -LiteralPath $p).Path
    if (-not (Test-Path -LiteralPath (Join-Path $p 'FlareUIPlus.toc'))) { throw "FlareUIPlus.toc not found in $p" }
    return $p
}

# Copies the addon's files into $stage: everything but its tests, build.sh, dist and dotfiles.
function Build-Plus([string]$src, [string]$stage) {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    $count = 0
    foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File -Force) {
        $rel = $f.FullName.Substring($src.Length + 1)
        $parts = $rel -split '[\\/]'
        if ($parts | Where-Object { $_.StartsWith('.') }) { continue }
        if ($parts[0] -in 'tests', 'dist' -or $rel -eq 'build.sh') { continue }
        $dst = Join-Path $stage $rel
        $dir = Split-Path $dst -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::Copy($f.FullName, $dst, $true)
        [IO.File]::SetLastWriteTimeUtc($dst, $f.LastWriteTimeUtc)
        $count++
    }
    Say "  built $count files in $stage"
}

# ---------------------------------------------------------------------------------------------- checks

function Test-Copy([string]$dir, [string]$toc, [bool]$isDev, [string]$luajit) {
    $label = Split-Path $dir -Leaf
    if (-not (Test-Path -LiteralPath (Join-Path $dir $toc))) { Bad "$label`: $toc missing"; return }
    Say "  ok: $toc present"

    if ($isDev) {
        $left = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Include *.lua, *.toc, *.xml |
            Select-String -Pattern 'AddOns[\\/]+FlareUI[\\/]', '\bFlareUI2?_DB\b' |
            Select-Object -First 5)
        if ($left.Count) {
            Bad "$label still refers to FlareUI paths or saved variables:"
            $left | ForEach-Object { Say ("    {0}:{1}: {2}" -f $_.Path.Substring($dir.Length + 1), $_.LineNumber, $_.Line.Trim()) }
        } else { Say '  ok: no Interface\AddOns\FlareUI\ path or FlareUI saved variable left' }
    }

    if (-not $luajit) { Warn "$label`: LuaJIT not found (PATH or mise), Lua files not checked"; return }
    # loadfile() compiles each file without running it: the same syntax check as `luajit -bl`, in one
    # process, and it also works with LuaJIT builds that ship without the jit.* modules -bl needs.
    $lua = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter *.lua)
    $list = [IO.Path]::GetTempFileName()
    $checker = [IO.Path]::GetTempFileName()
    [IO.File]::WriteAllLines($list, [string[]]($lua | ForEach-Object { $_.FullName }))
    [IO.File]::WriteAllText($checker, @'
local bad = 0
for path in io.lines(arg[1]) do
    local ok, err = loadfile(path)
    if not ok then bad = bad + 1; io.write(err, "\n") end
end
os.exit(bad == 0 and 0 or 1)
'@)
    $errs = @(& $luajit $checker $list 2>&1)
    $code = $LASTEXITCODE
    Remove-Item -LiteralPath $list, $checker -ErrorAction SilentlyContinue
    if ($code) {
        Bad "$label`: Lua files that do not parse:"
        $errs | ForEach-Object { Say "    $_" }
    } else { Say "  ok: all $($lua.Count) Lua files parse" }
}

# ---------------------------------------------------------------------------------------------- main

if ($BuildTo) {
    $luajit = Find-LuaJIT
    if (-not $luajit) { throw 'LuaJIT not found (PATH or mise): the builds cannot be checked' }
    New-Item -ItemType Directory -Path $BuildTo -Force | Out-Null
    $BuildTo = (Resolve-Path -LiteralPath $BuildTo).Path
    foreach ($name in 'FlareUI', 'FlareUIDev') {
        $dev = $name -eq 'FlareUIDev'
        Say ''
        Say "$name, from $Repo ($((& git -C $Repo branch --show-current 2>$null)))"
        $stage = Join-Path $BuildTo $name
        Build-Dev $stage $dev
        Test-Copy $stage "$name.toc" $dev $luajit
    }
    $plus = Resolve-PlusPath
    Say ''
    if ($plus) {
        Say "FlareUIPlus, from $plus"
        $stage = Join-Path $BuildTo 'FlareUIPlus'
        Build-Plus $plus $stage
        Test-Copy $stage 'FlareUIPlus.toc' $false $luajit
    } else { Say 'FlareUIPlus: skipped (no FlareUIPlus folder)' }
    if ($Problems) { Bad "$Problems check(s) failed"; exit 1 }
    Say ''
    Say "Built in $BuildTo."
    exit 0
}

if ($DryRun) { Say 'Dry run: nothing in AddOns will change.' }
$found = Find-AddOns
$addOns = $found.Path
Say "AddOns: $addOns ($($found.From))"
Test-GameRunning $addOns
$luajit = Find-LuaJIT

if (-not $SkipDev) {
    Say ''
    Say "FlareUIDev, from $Repo ($((& git -C $Repo branch --show-current 2>$null)))"
    $stage = Join-Path ([IO.Path]::GetTempPath()) 'flareui-install\FlareUIDev'
    Build-Dev $stage
    Test-Copy $stage 'FlareUIDev.toc' $true $luajit
    if ($Problems) { Bad 'the built copy failed its checks: nothing was installed'; exit 1 }
    $target = Get-Target $addOns 'FlareUIDev'
    $files = Invoke-Mirror $stage $target @()
    $Summary.Add((Show-Changes $files $target))
    if (-not $DryRun) { Test-Copy $target 'FlareUIDev.toc' $true $luajit }
}

if (-not $SkipPlus) {
    Say ''
    $plus = Resolve-PlusPath
    if (-not $plus) {
        Say 'FlareUIPlus: skipped (no -PlusPath, no FlareUIPlus folder in or next to this clone)'
        $Summary.Add('FlareUIPlus: skipped')
    } else {
        Say "FlareUIPlus, from $plus"
        $stage = Join-Path ([IO.Path]::GetTempPath()) 'flareui-install\FlareUIPlus'
        Build-Plus $plus $stage
        Test-Copy $stage 'FlareUIPlus.toc' $false $luajit
        if ($Problems) { Bad 'the built copy failed its checks: FlareUIPlus was not installed'; exit 1 }
        $target = Get-Target $addOns 'FlareUIPlus'
        $files = Invoke-Mirror $stage $target @()
        $Summary.Add((Show-Changes $files $target))
        if (-not $DryRun) { Test-Copy $target 'FlareUIPlus.toc' $false $luajit }
    }
}

Say ''
Say ("Done{0}." -f $(if ($DryRun) { ' (dry run)' } else { '' }))
$Summary | ForEach-Object { Say "  $_" }
Say 'AddOns\FlareUI was not touched. Enable only one of FlareUI / FlareUIDev in game.'
if ($Problems) { Bad "$Problems check(s) failed"; exit 1 }
