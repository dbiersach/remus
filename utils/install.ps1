# Configure a working Remus checkout without removing any source files.
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
$workshopRoot = Split-Path -Parent $PSScriptRoot
if (-not $PSCmdlet.ShouldProcess($workshopRoot, 'Install VS Code extensions, run uv sync, and register Remus1 through Remus8 in Lucas Chess')) {
    return
}

$lucasFolder = Join-Path $env:LOCALAPPDATA 'Programs\LucasChessR'
if (-not (Test-Path -LiteralPath (Join-Path $lucasFolder 'bin\LucasR.exe') -PathType Leaf)) {
    throw 'Install Lucas Chess in its default location, open it once, close it, then rerun installation.'
}
if (-not (Test-Path -LiteralPath (Join-Path $lucasFolder 'UserData\__Config__') -PathType Container)) {
    throw 'Open Lucas Chess once to initialize its configuration, close it, then rerun installation.'
}
function Assert-LucasClosed {
    if (Get-Process -Name 'LucasR' -ErrorAction SilentlyContinue) {
        throw 'Close Lucas Chess before running setup so it cannot overwrite the engine registrations.'
    }
}
Assert-LucasClosed

Get-Command uv -ErrorAction Stop | Out-Null
Get-Command code -ErrorAction Stop | Out-Null
Push-Location -LiteralPath $workshopRoot
try {
    & (Join-Path $PSScriptRoot 'install_vscode_extensions.ps1')
    & uv sync
    if ($LASTEXITCODE -ne 0) { throw "uv sync failed with exit code $LASTEXITCODE." }

    Assert-LucasClosed
    & (Join-Path $workshopRoot '.venv\Scripts\python.exe') (Join-Path $PSScriptRoot 'install_lucas_engines.py')
    if ($LASTEXITCODE -ne 0) { throw "Lucas Chess engine registration failed with exit code $LASTEXITCODE." }
}
finally { Pop-Location }

Write-Host 'Remus installation complete. Open Remus.code-workspace and check External engines in Lucas Chess.'
