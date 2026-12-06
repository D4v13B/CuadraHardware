#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "installer\install-local-ca.ps1"
$executable = Join-Path $PSScriptRoot "cuadra-pos-agent.exe"

if (-not (Test-Path -LiteralPath $script)) {
    throw "No se encontró installer\install-local-ca.ps1. Extraiga todo el ZIP."
}

& $script -Action Install -ExecutablePath $executable