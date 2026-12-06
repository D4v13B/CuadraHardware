#Requires -RunAsAdministrator
#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "lib\version.ps1")

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Stop-StrayAgentProcesses {
    Get-Process -Name cuadra-pos-agent -ErrorAction SilentlyContinue | Stop-Process -Force
    foreach ($port in @(17443, 17442)) {
        $listeners = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue
        foreach ($listener in $listeners) {
            if ($listener.OwningProcess -ne 0) {
                Stop-Process -Id $listener.OwningProcess -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Start-Sleep -Seconds 1
}

$logFile = Join-Path $ProjectRoot "dist\cuadra-e2e.log"
Start-Transcript -LiteralPath $logFile -Force | Out-Null
try {

Stop-StrayAgentProcesses

$version = Get-ProjectVersion -ProjectRoot $ProjectRoot
$zip = Join-Path $ProjectRoot "dist\CuadraPOSAgent-$version-windows-x64.zip"
$stage = Join-Path $env:TEMP "CuadraPOSAgent-e2e-$version"
$manager = Join-Path $ProjectRoot "installer\manage-service.ps1"

if (-not (Test-Path -LiteralPath $zip)) {
    throw "No existe el ZIP de release: $zip. Ejecute installer\build-release-zip.ps1 primero."
}

Write-Step "Desinstalación limpia (servicio, binario y datos)"
if (Get-Service -Name CuadraPosAgent -ErrorAction SilentlyContinue) {
  & $manager Uninstall -RemoveData
}
else {
    Write-Host "No había servicio instalado; se omite la desinstalación."
}

Write-Step "Extracción del paquiente ZIP $version"
if (Test-Path -LiteralPath $stage) {
    Remove-Item -LiteralPath $stage -Recurse -Force
}
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force

foreach ($required in @("Install.ps1", "Uninstall.ps1", "Install-LocalCa.ps1", "installer\manage-service.ps1", "installer\install-local-ca.ps1", "cuadra-pos-agent.exe")) {
    $path = Join-Path $stage $required
    if (-not (Test-Path -LiteralPath $path)) {
        throw "El ZIP no contiene $required"
    }
}

Write-Step "Instalación desde Install.ps1 (servicio + certificados automáticos)"
Stop-StrayAgentProcesses
Set-Location $stage
& (Join-Path $stage "Install.ps1")
Set-Location $ProjectRoot

Write-Step "Estado de la CA local"
& (Join-Path $stage "installer\install-local-ca.ps1") -Action Status
if ($LASTEXITCODE -ne 0) {
    throw "La CA local no quedó en estado correcto."
}

Write-Step "Reparación idempotente con Install-LocalCa.ps1"
& (Join-Path $stage "Install-LocalCa.ps1")
if ($LASTEXITCODE -ne 0) {
    throw "Install-LocalCa.ps1 falló."
}

Write-Step "Health check del servicio"
& (Join-Path $stage "installer\manage-service.ps1") Status
if ($LASTEXITCODE -ne 0) {
    throw "manage-service.ps1 Status falló."
}

Write-Step "HTTPS sin advertencia de certificado (Invoke-RestMethod)"
$health = Invoke-RestMethod -Uri "https://localhost:17443/health"
$identity = Invoke-RestMethod -Uri "https://localhost:17443/v1/device/identity"
Write-Host "health:" ($health | ConvertTo-Json -Compress)
Write-Host "identity:" ($identity | ConvertTo-Json -Compress)

if ($health.version -ne $version) {
    throw "La versión en /health ($($health.version)) no coincide con $version."
}

Write-Step "Desinstalación con Uninstall.ps1 del paquete (conserva datos)"
Set-Location $stage
& (Join-Path $stage "Uninstall.ps1")
Set-Location $ProjectRoot
if (Get-Service -Name CuadraPosAgent -ErrorAction SilentlyContinue) {
    throw "El servicio sigue registrado tras Uninstall.ps1."
}

Write-Step "Reinstalación final desde el mismo ZIP"
Stop-StrayAgentProcesses
Set-Location $stage
& (Join-Path $stage "Install.ps1")
Set-Location $ProjectRoot

$health = Invoke-RestMethod -Uri "https://localhost:17443/health"
Write-Host "Reinstalación OK. version=$($health.version) status=$($health.status)"

Write-Host ""
Write-Host "E2E local completado correctamente para la versión $version." -ForegroundColor Green
}
finally {
    Stop-Transcript | Out-Null
    Write-Host "Log: $logFile"
}