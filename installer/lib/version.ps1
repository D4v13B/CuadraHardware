function Get-InstallerProjectRoot {
    $installerDir = Split-Path -Parent $PSScriptRoot
    return (Resolve-Path (Join-Path $installerDir "..")).Path
}

function Get-ProjectVersion {
    param(
        [string]$ProjectRoot = (Get-InstallerProjectRoot)
    )

    $cargoToml = Join-Path $ProjectRoot "Cargo.toml"
    if (-not (Test-Path -LiteralPath $cargoToml)) {
        throw "No se encontró Cargo.toml en $ProjectRoot."
    }
    $contents = Get-Content -LiteralPath $cargoToml -Raw
    if ($contents -notmatch '(?m)^version = "(\d+\.\d+\.\d+)"\s*$') {
        throw "No se pudo leer la versión desde Cargo.toml."
    }
    return $Matches[1]
}

function Assert-ProjectVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Version,

        [string]$ProjectRoot = (Get-InstallerProjectRoot)
    )

    $cargoVersion = Get-ProjectVersion -ProjectRoot $ProjectRoot
    if ($cargoVersion -ne $Version) {
        throw "La versión solicitada ($Version) no coincide con Cargo.toml ($cargoVersion)."
    }
}