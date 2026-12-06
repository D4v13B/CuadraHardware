param(
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,

    [switch]$SkipTests,
    [switch]$SkipMsi,
    [switch]$SkipZip,
    [switch]$SkipSetup
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "lib\version.ps1")
$projectRoot = Get-InstallerProjectRoot
if (-not $Version) {
    $Version = Get-ProjectVersion -ProjectRoot $projectRoot
}
Assert-ProjectVersion -Version $Version -ProjectRoot $projectRoot

$dist = Join-Path $projectRoot "dist"
$msi = Join-Path $dist "CuadraPOSAgent-$Version-x64.msi"
$zip = Join-Path $dist "CuadraPOSAgent-$Version-windows-x64.zip"
$setup = Join-Path $dist "CuadraPOSAgent-Setup-$Version.exe"
$isccCandidates = @(
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
)

Push-Location $projectRoot
try {
    foreach ($command in @("cargo")) {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            throw "No se encontró '$command'. Instale Rust antes de generar el release."
        }
    }
    if (-not $SkipMsi -and -not (Get-Command "wix" -ErrorAction SilentlyContinue)) {
        throw "No se encontró 'wix'. Consulte docs/INSTALLATION.md para instalar WiX."
    }

    & (Join-Path $projectRoot "assets\generate-assets.ps1")
    cargo fmt --check
    if ($LASTEXITCODE -ne 0) { throw "cargo fmt falló" }
    cargo clippy --release --target x86_64-pc-windows-msvc -- -D warnings
    if ($LASTEXITCODE -ne 0) { throw "cargo clippy falló" }
    if (-not $SkipTests) {
        cargo test --release --target x86_64-pc-windows-msvc
        if ($LASTEXITCODE -ne 0) { throw "cargo test falló" }
    }
    cargo build --release --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE -ne 0) { throw "cargo build falló" }

    New-Item -ItemType Directory -Path $dist -Force | Out-Null

    if (-not $SkipMsi) {
        wix build ".\installer\Product.wxs" -arch x64 `
            -ext WixToolset.UI.wixext -ext WixToolset.Util.wixext `
            -d "ProductVersion=$Version" -out $msi
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $msi)) {
            throw "No se generó el MSI."
        }
        Write-Host "MSI generado: $msi"
    }

    if (-not $SkipZip) {
        & (Join-Path $PSScriptRoot "build-release-zip.ps1") `
            -Version $Version -SkipChecks -SkipBuild
        if ($LASTEXITCODE -ne 0) { throw "No se generó el ZIP." }
    }

    if (-not $SkipSetup) {
        $iscc = $isccCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($iscc) {
            & $iscc "/DMyAppVersion=$Version" ".\installer\CuadraPOSAgent.iss"
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $setup)) {
                throw "No se generó CuadraPOSAgent-Setup-$Version.exe."
            }
            Write-Host "Setup generado: $setup"
        }
        else {
            Write-Warning "Inno Setup 6 no está instalado; se omitió el Setup.exe."
        }
    }

    $artifacts = Get-ChildItem -LiteralPath $dist -File |
        Where-Object { $_.Name -like "*$Version*" }
    if ($artifacts.Count -eq 0) {
        throw "No se encontraron artefactos de la versión $Version en dist\."
    }

    $sums = foreach ($artifact in ($artifacts | Sort-Object Name)) {
        $hash = (Get-FileHash -LiteralPath $artifact.FullName -Algorithm SHA256).Hash
        "$hash  $($artifact.Name)"
    }
    $sums | Set-Content (Join-Path $dist "SHA256SUMS.txt") -Encoding ascii
    Copy-Item (Join-Path $projectRoot "CHANGELOG.md") (Join-Path $dist "CHANGELOG-$Version.md") -Force

    Write-Host ""
    Write-Host "Release $Version listo en dist\:"
    foreach ($artifact in $artifacts) {
        Write-Host "  $($artifact.FullName)"
    }
    Write-Host "  $(Join-Path $dist 'SHA256SUMS.txt')"
}
finally {
    Pop-Location
}