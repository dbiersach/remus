# Run .\install.ps1 for regular use. Preview classroom cleanup with -Student -WhatIf
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    [Parameter(ParameterSetName = 'Student')][switch]$Student,
    [Parameter(ParameterSetName = 'Repair')][switch]$Repair
)

$ErrorActionPreference = 'Stop'
$workshopRoot = $PSScriptRoot
$readyFile = Join-Path $workshopRoot '.workshop-student.json'
$lucasFolder = Join-Path $env:LOCALAPPDATA 'Programs\LucasChessR'
$configFolder = Join-Path $lucasFolder 'UserData\__Config__'

function Assert-LucasClosed {
    if (Get-Process -Name 'LucasR' -ErrorAction SilentlyContinue) {
        throw 'Close Lucas Chess before running setup so it cannot overwrite the engine registrations.'
    }
}

function Install-WorkshopExtensions {
    $extensions = @(
        'anthropic.claude-code'
        'charliermarsh.ruff'
        'davidanson.vscode-markdownlint'
        'ms-python.debugpy'
        'ms-python.python'
        'ms-python.vscode-pylance'
        'oderwat.indent-rainbow'
        'streetsidesoftware.code-spell-checker'
        'tomoki1207.pdf'
        'usernamehw.errorlens'
    )
    Write-Host 'Checking VS Code extensions ...'
    $installed = @(code --list-extensions)
    if ($LASTEXITCODE -ne 0) { throw 'Could not list VS Code extensions.' }
    $failed = @()
    foreach ($extension in $extensions) {
        if ($installed -contains $extension) { continue }
        code --install-extension $extension --force
        if ($LASTEXITCODE -ne 0) { $failed += $extension }
    }
    if ($failed.Count) { throw "Could not install $($failed -join ', '). Check your connection and rerun this script." }

    # Installing Python can also install Python Environments
    $installed = @(code --list-extensions)
    if ($LASTEXITCODE -ne 0) { throw 'Could not check the installed VS Code extensions.' }
    foreach ($extension in @('ms-python.isort', 'ms-python.vscode-python-envs')) {
        if ($installed -contains $extension) {
            code --uninstall-extension $extension --force
            if ($LASTEXITCODE -ne 0) { throw "Could not remove $extension." }
        }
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

# Only classroom copies lose Python solutions and Git history
if ($Student) {
    if (Test-Path -LiteralPath $readyFile) { throw 'Student setup has already run. Omit -Student to keep student work.' }
    foreach ($requiredFile in @('pyproject.toml', 'uv.lock', '.python-version', 'Remus.code-workspace', 'utils/lucas_chess.py')) {
        if (-not (Test-Path -LiteralPath (Join-Path $workshopRoot $requiredFile) -PathType Leaf)) {
            throw "Not a complete workshop clone: missing $requiredFile"
        }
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

    # Resolve and validate every deletion before running external setup commands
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
    if ($WhatIfPreference) {
        Write-Host 'Preview: install Remus, then remove the following files and folders.'
        foreach ($path in $cleanupPaths) { Write-Host "Would remove: $path" }
        return
    }
    $action = 'Install Remus and delete local Python engines, Git history and private materials'
} elseif ($Repair) {
    $action = 'Repair Remus1 through Remus8 in Lucas Chess'
} else {
    $action = 'Run uv sync --locked, install VS Code extensions and register Remus1 through Remus8 in Lucas Chess'
}
if (-not $PSCmdlet.ShouldProcess($workshopRoot, $action)) { return }

if (-not (Test-Path -LiteralPath (Join-Path $lucasFolder 'bin\LucasR.exe') -PathType Leaf)) {
    throw 'Install Lucas Chess in its default location, open it once, close it, then rerun installation.'
}
if (-not (Test-Path -LiteralPath $configFolder -PathType Container)) {
    throw 'Open Lucas Chess once to initialize its configuration, close it, then rerun installation.'
}
Assert-LucasClosed
Push-Location -LiteralPath $workshopRoot
try {
    if (-not $Repair) {
        if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
            throw 'Install uv with winget install --id astral-sh.uv -e, then open a new terminal.'
        }
        if (-not (Get-Command code -ErrorAction SilentlyContinue)) {
            throw 'Install VS Code and add code to PATH, then open a new terminal.'
        }
        Write-Host 'Setting up the Remus workspace in .venv ...'
        uv sync --locked
        if ($LASTEXITCODE -ne 0) { throw 'uv could not sync the Remus environment.' }
        Install-WorkshopExtensions
    }
    $python = Join-Path $workshopRoot '.venv\Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) { throw 'Missing .venv. Run .\install.ps1 first.' }
    Assert-LucasClosed
    & $python -m utils.lucas_chess $lucasFolder $configFolder
    if ($LASTEXITCODE -ne 0) { throw "Lucas Chess engine registration failed with exit code $LASTEXITCODE." }
}
finally { Pop-Location }

if ($Student) {
    # Recheck every target before deleting any files
    foreach ($path in $cleanupPaths + $readyFile) {
        $null = Get-WorkshopChild ($path.Substring($workshopRoot.Length + 1))
    }
    foreach ($path in $cleanupPaths) {
        Remove-Item -LiteralPath $path -Recurse -Force
    }
    @{ prepared = $true; layout = 1 } | ConvertTo-Json | Set-Content -LiteralPath $readyFile -Encoding utf8
    Write-Host 'Workshop setup complete. Type the engine modules from the period screenshots.'
} else {
    Write-Host 'Remus installation complete. Open Remus.code-workspace and check External engines in Lucas Chess.'
}
