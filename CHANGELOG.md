# Registro de cambios

## 0.1.7 — 2026-12-06

### Nuevo

- Endpoint `GET /v1/device/identity` (MAC primaria y plataforma para licenciamiento POS).
- `Uninstall.ps1` y `Install-LocalCa.ps1` en el paquete ZIP.
- Script `installer/install-local-ca.ps1` para instalar o reparar la CA local con la API de certificados de Windows.
- Script `installer/e2e-local.ps1` para validar desinstalación, instalación ZIP y certificados en local.
- Argumento `--uninstall-ca` en el ejecutable.

### Mejorado

- CORS refleja `Origin` y admite credenciales del navegador (`Access-Control-Allow-Credentials`).
- Reintentos al iniciar el servicio tras `Install` para evitar fallos transitorios.
- Instalación HTTPS idempotente (`certutil` + comprobación por huella).
- Inno Setup y `manage-service.ps1` usan el script de certificados en lugar de confiar solo en `--install-ca`.
- MSI y desinstalación Inno quitan la CA local cuando corresponde.
- `build-release.ps1` genera MSI, ZIP, Setup (si hay Inno Setup) y `SHA256SUMS.txt` en un solo paso.

## 0.1.6

- Compatibilidad de corte con impresoras XP-80.

## 0.1.5

- El agente continúa si no puede crear `agent.log`; reparación de permisos en instalación.

## 0.1.4

- Soporte para `config.json` con BOM UTF-8; `startup-error.log`.

## 0.1.3

- Enlace estático del runtime de Visual C++.

## 0.1.2

- Diagnóstico automático cuando falla el arranque del servicio.

## 0.1.1

- HTTP de respaldo y mejoras del instalador.