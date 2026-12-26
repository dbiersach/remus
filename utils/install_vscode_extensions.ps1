$ErrorActionPreference = 'Stop'
$env:NODE_NO_WARNINGS = "1"
$installed = @(& code --list-extensions)
if ($LASTEXITCODE -ne 0) { throw "Unable to list VS Code extensions." }
& code --install-extension anthropic.claude-code --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension charliermarsh.ruff --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension davidanson.vscode-markdownlint --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension ms-python.debugpy --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
if ($installed -contains 'ms-python.isort') {
    & code --uninstall-extension ms-python.isort --force
    if ($LASTEXITCODE -ne 0) { throw "VS Code extension removal failed." }
}
& code --install-extension ms-python.python --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension ms-python.vscode-pylance --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension oderwat.indent-rainbow --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension streetsidesoftware.code-spell-checker --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension tomoki1207.pdf --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }
& code --install-extension usernamehw.errorlens --force
if ($LASTEXITCODE -ne 0) { throw "VS Code extension installation failed." }

# The Python extension pack can add Python Environments during installation.
$environments = 'ms-python.vscode-python-envs'
$installed = @(& code --list-extensions)
if ($LASTEXITCODE -ne 0) { throw "Unable to check for Python Environments." }
if ($installed -contains $environments) {
    & code --uninstall-extension $environments --force
    if ($LASTEXITCODE -ne 0) { throw "Unable to uninstall Python Environments." }
    $installed = @(& code --list-extensions)
    if ($LASTEXITCODE -ne 0) { throw "Unable to verify removal of Python Environments." }
    if ($installed -contains $environments) { throw "Python Environments is still installed." }
}
Write-Host 'Verified that Python Environments is absent from the VS Code profile.'
