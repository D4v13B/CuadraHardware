# Instalación y administración del servicio

## Paquete ZIP para clientes

Descargue `CuadraPOSAgent-<versión>-windows-x64.zip` desde la página de releases
de GitHub, extraiga todo su contenido y ejecute `Install.ps1` como administrador.
El paquete contiene el ejecutable, la configuración predeterminada y los scripts
necesarios para registrar el servicio y el certificado local.

## Comportamiento esperado en producción

El agente debe ejecutarse como servicio de Windows. Abrir el `.exe` directamente
lo ejecuta en modo consola y lo hace depender de esa ventana.

El servicio instalado:

- se llama `CuadraPosAgent`;
- utiliza la cuenta `LocalSystem`;
- inicia automáticamente con Windows;
- se reinicia si termina por error;
- no muestra una terminal;
- sirve la interfaz en `https://localhost:17443/tester` y
  `http://localhost:17442/tester`.

## Instalación sin MSI

Primero genere el ejecutable:

```powershell
cargo build --release --target x86_64-pc-windows-msvc
```

Abra PowerShell como administrador:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\installer\manage-service.ps1 Install
```

La acción `Install`:

1. Copia el ejecutable a `C:\Program Files\Cuadra POS Agent`.
2. Crea o conserva `config.json` en `ProgramData`.
3. Genera certificados únicos para la PC e instala la CA local.
4. Registra el servicio con inicio automático.
5. Configura tres intentos de recuperación.
6. Inicia el servicio.
7. Crea un acceso en el menú Inicio para abrir la interfaz.

## Administración

Todos los comandos salvo `Status` requieren PowerShell como administrador.

```powershell
# Estado del servicio y health check
.\installer\manage-service.ps1 Status

# Iniciar
.\installer\manage-service.ps1 Start

# Detener temporalmente
.\installer\manage-service.ps1 Stop

# Detener y deshabilitar el inicio automático
.\installer\manage-service.ps1 Disable

# Rehabilitar e iniciar
.\installer\manage-service.ps1 Enable

# Desinstalar conservando datos
.\installer\manage-service.ps1 Uninstall

# Desinstalar y borrar configuración, token, certificados y logs
.\installer\manage-service.ps1 Uninstall -RemoveData
```

Desde el paquete ZIP también puede usar `Uninstall.ps1` (equivalente a los comandos
anteriores) y `Install-LocalCa.ps1` para volver a confiar la CA sin reinstalar el
servicio.

## Certificado local (HTTPS)

La instalación confía automáticamente la CA única del equipo en
`LocalMachine\Root`. El script `installer\install-local-ca.ps1` es idempotente: puede
ejecutarse varias veces tras un fallo o una actualización.

```powershell
# Reparar confianza HTTPS sin tocar el servicio
.\Install-LocalCa.ps1

# Diagnóstico
.\installer\install-local-ca.ps1 -Action Status
```

Si la instalación de la CA falla, el agente continúa sólo por HTTP hasta que se
ejecute la reparación anterior como administrador.

`Stop` no cambia el tipo de inicio: Windows podrá iniciarlo en el próximo
arranque. Use `Disable` para detenerlo de forma permanente hasta ejecutar
`Enable`.

## Actualización manual

Compile la nueva versión y vuelva a ejecutar:

```powershell
.\installer\manage-service.ps1 Install
```

El script detiene el servicio, reemplaza el binario, conserva los datos y vuelve
a iniciarlo.

## Generar todos los artefactos de release

En una máquina Windows con Rust, WiX e Inno Setup 6 (opcional para el
`Setup.exe`):

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\installer\build-release.ps1
```

La versión se lee de `Cargo.toml` (actualmente **0.1.7**). Salida en `dist\`:

- `CuadraPOSAgent-<versión>-windows-x64.zip`
- `CuadraPOSAgent-<versión>-x64.msi`
- `CuadraPOSAgent-Setup-<versión>.exe` (si Inno Setup está instalado)
- `SHA256SUMS.txt`
- `CHANGELOG-<versión>.md`

Para omitir pruebas o algún formato:

```powershell
.\installer\build-release.ps1 -SkipTests
.\installer\build-release.ps1 -SkipSetup
.\installer\build-release.ps1 -SkipMsi -SkipSetup
```

## MSI con WiX

Requisitos adicionales:

```powershell
dotnet tool install --global wix
wix extension add WixToolset.UI.wixext
wix extension add WixToolset.Util.wixext
```

Construcción:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\installer\build-installer.ps1
```

Salida:

```text
dist\CuadraPOSAgent-0.1.7-x64.msi
dist\SHA256SUMS.txt
```

El MSI registra e inicia el mismo servicio mediante `ServiceInstall` y
`ServiceControl`.

## Setup.exe opcional

Con Inno Setup 6 instalado:

```powershell
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" `
  "/DMyAppVersion=0.1.7" `
  ".\installer\CuadraPOSAgent.iss"
```

Salida esperada:

```text
dist\CuadraPOSAgent-Setup-0.1.7.exe
```

## Verificación posterior

```powershell
Get-Service CuadraPosAgent
Get-NetTCPConnection -LocalPort 17443 -State Listen
Invoke-RestMethod https://localhost:17443/health
Get-ChildItem "C:\ProgramData\Cuadra ERP\Cuadra POS Agent\logs"
```
