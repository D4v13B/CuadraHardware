#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [switch]$RemoveData
)

$ErrorActionPreference = "Stop"
$manager = Join-Path $PSScriptRoot "installer\manage-service.ps1"

if (-not (Test-Path -LiteralPath $manager)) {
    throw "No se encontró installer\manage-service.ps1. Extraiga todo el ZIP antes de desinstalar."
}

if ($RemoveData) {
    & $manager Uninstall -RemoveData
}
else {
    & $manager Uninstall
}