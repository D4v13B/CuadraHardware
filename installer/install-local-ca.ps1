#Requires -Version 5.1
<#
.SYNOPSIS
    Instala o quita la CA local de Cuadra POS Agent en el almacén raíz del equipo.
.DESCRIPTION
    Genera los certificados con el ejecutable del agente si faltan y confía la CA en
    LocalMachine\Root mediante la API de certificados. Es idempotente y puede repetirse
    después de una instalación fallida o desde el menú de reparación.
#>
[CmdletBinding()]
param(
    [ValidateSet("Install", "Uninstall", "Status")]
    [string]$Action = "Install",

    [string]$ExecutablePath = (Join-Path $env:ProgramFiles "Cuadra POS Agent\cuadra-pos-agent.exe"),

    [string]$DataDirectory = (Join-Path $env:ProgramData "Cuadra ERP\Cuadra POS Agent")
)

$ErrorActionPreference = "Stop"

$script:RootCaSubject = "Cuadra POS Local Root CA"

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RootCaPath {
    return Join-Path $DataDirectory "certs\root-ca.crt"
}

function Get-RootCaCertificate {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }
    return New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($Path)
}

function Get-LocalMachineRootStore {
    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store(
        [System.Security.Cryptography.X509Certificates.StoreName]::Root,
        [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine
    )
    $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
    return $store
}

function Get-TrustedCuadraRootCertificates {
    $store = Get-LocalMachineRootStore
    try {
        return $store.Certificates.Find(
            [System.Security.Cryptography.X509Certificates.X509FindType]::FindBySubjectName,
            $script:RootCaSubject,
            $false
        )
    }
    finally {
        $store.Close()
    }
}

function Test-RootCaTrusted {
    param([Parameter(Mandatory = $true)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)

    $trusted = Get-TrustedCuadraRootCertificates
    foreach ($existing in $trusted) {
        if ($existing.Thumbprint -eq $Certificate.Thumbprint) {
            return $true
        }
    }
    return $false
}

function Import-RootCaCertificate {
    param([Parameter(Mandatory = $true)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)

    if (Test-RootCaTrusted -Certificate $Certificate) {
        return $true
    }

    $store = Get-LocalMachineRootStore
    try {
        $store.Add($Certificate)
        return $true
    }
    finally {
        $store.Close()
    }
}

function Remove-CuadraRootCaFromStore {
    param(
        [string]$Thumbprint
    )

    $store = Get-LocalMachineRootStore
    try {
        $removed = 0
        $trusted = $store.Certificates.Find(
            [System.Security.Cryptography.X509Certificates.X509FindType]::FindBySubjectName,
            $script:RootCaSubject,
            $false
        )
        foreach ($existing in $trusted) {
            if ($Thumbprint -and $existing.Thumbprint -ne $Thumbprint) {
                continue
            }
            $store.Remove($existing)
            $removed++
        }
        return $removed
    }
    finally {
        $store.Close()
    }
}

function Ensure-AgentCertificates {
    if (-not (Test-Path -LiteralPath $ExecutablePath)) {
        throw "No se encontró el ejecutable del agente: $ExecutablePath"
    }

    $rootPath = Get-RootCaPath
    if (Test-Path -LiteralPath $rootPath) {
        return
    }

    & $ExecutablePath --install-ca | Out-Null
    if (-not (Test-Path -LiteralPath $rootPath)) {
        if ($LASTEXITCODE -ne 0) {
            throw "No se pudieron generar los certificados locales (código $LASTEXITCODE)."
        }
        throw "El agente no generó $($rootPath)."
    }
}

if ($Action -ne "Status") {
    if (-not (Test-IsAdministrator)) {
        throw "Esta acción requiere PowerShell como administrador."
    }
}

switch ($Action) {
    "Install" {
        Ensure-AgentCertificates
        $root = Get-RootCaCertificate -Path (Get-RootCaPath)
        if ($null -eq $root) {
            throw "No se pudo leer la CA en $(Get-RootCaPath)."
        }
        [void](Import-RootCaCertificate -Certificate $root)
        Write-Host "Certificado local instalado (huella $($root.Thumbprint))."
        exit 0
    }

    "Uninstall" {
        $rootPath = Get-RootCaPath
        $thumbprint = $null
        if (Test-Path -LiteralPath $rootPath) {
            $root = Get-RootCaCertificate -Path $rootPath
            if ($null -ne $root) {
                $thumbprint = $root.Thumbprint
            }
        }
        $removed = Remove-CuadraRootCaFromStore -Thumbprint $thumbprint
        if ($removed -gt 0) {
            Write-Host "Se eliminaron $removed certificado(s) de CA de Cuadra del almacén raíz."
        }
        else {
            Write-Host "No había una CA de Cuadra en el almacén raíz de este equipo."
        }
        exit 0
    }

    "Status" {
        $rootPath = Get-RootCaPath
        $file = Get-RootCaCertificate -Path $rootPath
        $trusted = Get-TrustedCuadraRootCertificates
        [PSCustomObject]@{
            DataRootCaPath   = $rootPath
            DataRootExists   = [bool]$file
            DataThumbprint   = if ($file) { $file.Thumbprint } else { $null }
            TrustedInStore   = ($trusted.Count -gt 0)
            TrustedCount     = $trusted.Count
            TrustedThumbprints = @($trusted | ForEach-Object { $_.Thumbprint })
            MatchesDataFile  = if ($file) {
                @($trusted | Where-Object { $_.Thumbprint -eq $file.Thumbprint }).Count -gt 0
            }
            else {
                $false
            }
        } | Format-List
        if ($file -and -not (@($trusted | Where-Object { $_.Thumbprint -eq $file.Thumbprint }).Count -gt 0)) {
            exit 1
        }
        exit 0
    }
}