# Destructive classroom setup. Use -WhatIf to preview the files it removes.
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
$workshopRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')).TrimEnd('\', '/')
$readyFile = Join-Path $workshopRoot '.workshop-student.json'

foreach ($requiredFile in @('pyproject.toml', 'uv.lock', '.python-version', 'Remus.code-workspace', 'utils/install.ps1', 'utils/install_vscode_extensions.ps1', 'utils/install_lucas_engines.py')) {
    if (-not (Test-Path -LiteralPath (Join-Path $workshopRoot $requiredFile) -PathType Leaf)) {
        throw "Not a complete workshop clone: missing $requiredFile"
    }
}

function Get-WorkshopChild([string]$RelativePath) {
    $resolved = [IO.Path]::GetFullPath((Join-Path $workshopRoot $RelativePath))
    if (-not $resolved.StartsWith($workshopRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Path leaves the workshop clone: $RelativePath"
    }
    if (Test-Path -LiteralPath $resolved) {
        $item = Get-Item -LiteralPath $resolved -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Cleanup refuses links and junctions: $RelativePath"
        }
    }
    $ancestor = Split-Path -Parent $resolved
    while ($ancestor -ne $workshopRoot) {
        if (Test-Path -LiteralPath $ancestor) {
            if ((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Cleanup refuses a linked ancestor: $RelativePath"
            }
        }
        $ancestor = Split-Path -Parent $ancestor
    }
    return $resolved
}

$engineFolders = @()
for ($number = 1; $number -le 4; $number++) {
    $days = @(Get-ChildItem -LiteralPath $workshopRoot -Directory | Where-Object { $_.Name -like "Day $number - *" })
    if ($days.Count -ne 1) { throw "Expected one Day $number folder." }
    $folder = Get-WorkshopChild ($days[0].Name + "\Remus$number")
    foreach ($name in @("Remus$number.md", "remus$number.bat", "remus$number.sh", "verify_remus$number.py")) {
        if (-not (Test-Path -LiteralPath (Join-Path $folder $name) -PathType Leaf)) { throw "Missing supplied file: $name" }
    }
    if ($number -ge 2 -and -not (Test-Path -LiteralPath (Join-Path $folder 'piece_square_tables.json'))) { throw 'Missing supplied evaluation tables.' }
    if ($number -ge 3 -and -not (Test-Path -LiteralPath (Join-Path $folder 'opening_book.txt'))) { throw 'Missing supplied opening book.' }
    $linked = @(Get-ChildItem -LiteralPath $folder -Force -Recurse | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })
    if ($linked.Count) { throw "Cleanup refuses links or junctions in $folder" }
    $engineFolders += $folder
}
foreach ($number in 5..8) {
    if (-not (Test-Path -LiteralPath (Get-WorkshopChild "rust_engines\Remus$number\remus$number.exe") -PathType Leaf)) {
        throw "Missing supplied Remus$number executable."
    }
}

# Resolve and validate every deletion before running external setup commands.
$privateNames = @('.venv-ft', '.pytest_cache', '.ruff_cache', '.git', '.archive', 'instructor', 'admin', 'engines_student', 'engines_instructor', 'science_instructor', 'tmp', '.github', '.githooks', '.claude', '.codex', '.agents', 'AGENTS.md', 'CLAUDE.md', '.gitignore', '.gitattributes')
$cleanupPaths = @()
foreach ($number in 1..4) {
    $folder = $engineFolders[$number - 1]
    foreach ($file in Get-ChildItem -LiteralPath $folder -File -Force -Filter '*.py') {
        if ($file.Name -ne "verify_remus$number.py") { $cleanupPaths += $file.FullName }
    }
    $cache = Join-Path $folder '__pycache__'
    if (Test-Path -LiteralPath $cache) { $cleanupPaths += $cache }
}
foreach ($name in $privateNames) {
    $path = Get-WorkshopChild $name
    if (Test-Path -LiteralPath $path) {
        $linked = @(Get-ChildItem -LiteralPath $path -Force -Recurse -ErrorAction Stop | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })
        if ($linked.Count) { throw "Cleanup refuses a folder containing links or junctions: $name" }
        $cleanupPaths += $path
    }
}

$setupScripts = @()
foreach ($name in @('utils/linux/setup_student.sh', 'utils/setup_student.ps1')) {
    $path = Get-WorkshopChild $name
    if (Test-Path -LiteralPath $path -PathType Leaf) { $setupScripts += $path }
}
$null = Get-WorkshopChild '.workshop-student.json'

if ($WhatIfPreference) {
    Write-Host 'Preview: run install.ps1, then remove the following files and folders.'
    foreach ($path in $cleanupPaths + $setupScripts) { Write-Host "Would remove: $path" }
    return
}
if (-not $PSCmdlet.ShouldProcess($workshopRoot, 'Install Remus and delete local Python engines, Git history, private materials and both student setup scripts')) {
    return
}

& (Join-Path $PSScriptRoot 'install.ps1') -Confirm:$false

# Check the full list again before deleting anything, including both entry points.
foreach ($path in $cleanupPaths + $setupScripts + $readyFile) {
    $null = Get-WorkshopChild ($path.Substring($workshopRoot.Length + 1))
}
foreach ($path in $cleanupPaths) {
    Remove-Item -LiteralPath $path -Recurse -Force
}
@{ prepared = $true; layout = 1 } | ConvertTo-Json | Set-Content -LiteralPath $readyFile -Encoding utf8
foreach ($path in $setupScripts) {
    Remove-Item -LiteralPath $path -Force
}
Write-Host 'Workshop setup complete. Type the engine modules from the period screenshots.'
