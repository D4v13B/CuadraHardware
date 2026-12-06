# Solución de problemas

## Falta `VCRUNTIME140.dll`

Actualice a la versión 0.1.3 o posterior. Estas versiones enlazan el runtime de
Visual C++ de forma estática y no requieren instalar el Visual C++
Redistributable en la PC cliente.

## El `.exe` abre una terminal y se cierra

El ejecutable no es un programa de escritorio tradicional. Sin instalación se
ejecuta en modo consola. Para ver el error:

```powershell
.\target\x86_64-pc-windows-msvc\release\cuadra-pos-agent.exe --console
```

Para producción, instálelo como servicio y abra la interfaz desde el menú Inicio:

```powershell
.\installer\manage-service.ps1 Install
```

## Error `10048`: puerto ocupado

Otra instancia ya escucha en `17443`:

```powershell
Get-NetTCPConnection -LocalPort 17443 -State Listen
```

Compruebe primero si el servicio ya funciona:

```powershell
Get-Service CuadraPosAgent
Invoke-RestMethod https://localhost:17443/health
```

No inicie una segunda copia si el servicio está activo.

## El servicio no está instalado

```powershell
Get-Service CuadraPosAgent
```

Si devuelve que no existe, abra PowerShell como administrador:

```powershell
.\installer\manage-service.ps1 Install
```

## El servicio se detiene

Desde la versión 0.1.2, el instalador muestra automáticamente el estado del
servicio, los procesos que ocupan sus puertos y las últimas líneas de
`agent.log` cuando `Start-Service` falla.

La versión 0.1.4 también acepta archivos `config.json` guardados por Windows
PowerShell 5 con marca UTF-8 BOM. Los errores que ocurren antes de inicializar
`agent.log` quedan registrados en `startup-error.log`, junto a `config.json`.

Desde la versión 0.1.5, un error de permisos al crear `agent.log` no detiene el
agente. El instalador repara los permisos del directorio de datos para
`LocalSystem`, administradores y el usuario que realiza la instalación; si el
archivo sigue sin poder crearse, el agente continúa usando la salida estándar.

El modo servicio utiliza únicamente las señales del Administrador de control de
servicios de Windows. `Ctrl+C` se registra sólo en el modo consola, ya que un
servicio no tiene una consola asociada.

Revise:

```powershell
Get-Service CuadraPosAgent
Get-Content "C:\ProgramData\Cuadra ERP\Cuadra POS Agent\logs\agent.log*" -Tail 100
sc.exe queryex CuadraPosAgent
```

Confirme que `config.json` es JSON válido y que el puerto está libre.

## Detenerlo definitivamente

`Stop` es temporal porque el servicio conserva inicio automático. Use:

```powershell
.\installer\manage-service.ps1 Disable
```

Para reactivarlo:

```powershell
.\installer\manage-service.ps1 Enable
```

## Advertencia de certificado

Abra PowerShell como administrador en la carpeta del ZIP o del proyecto:

```powershell
.\Install-LocalCa.ps1
```

Si instaló con Inno Setup o desde `Program Files`:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File "C:\Program Files\Cuadra POS Agent\install-local-ca.ps1" `
  -Action Install
```

Compruebe el estado:

```powershell
.\installer\install-local-ca.ps1 -Action Status
```

También puede usarse el ejecutable (menos tolerante si `certutil` falla):

```powershell
& "C:\Program Files\Cuadra POS Agent\cuadra-pos-agent.exe" --install-ca
```

Cierre y vuelva a abrir el navegador. Confirme que la fecha y hora de Windows son
correctas y que ejecutó PowerShell como administrador.

## `401 credenciales inválidas`

Lea el token sin espacios adicionales:

```powershell
$token = (Get-Content `
  "C:\ProgramData\Cuadra ERP\Cuadra POS Agent\agent-token" -Raw).Trim()
```

Envíelo como `Bearer`. La interfaz `/tester` gestiona su acceso interno y no
requiere pegarlo.

## Error de CORS

El agente refleja el encabezado `Origin` y admite tanto peticiones normales como
clientes configurados con `credentials: "include"` o `withCredentials: true`.
También responde al preflight de acceso a red privada requerido por los
navegadores para llamar a loopback.

Si el POS se sirve por HTTPS, llame a `https://localhost:17443`; los navegadores
pueden bloquear una llamada HTTP desde una página HTTPS como contenido mixto
antes de contactar al agente. Si persiste el error, abra primero
`https://localhost:17443/health`: una advertencia de certificado indica un
problema TLS, no CORS. Instale la CA local como se explica arriba y reinicie el
navegador.

## No aparecen impresoras

1. Compruebe que la impresora aparece en Configuración de Windows.
2. Reinicie el servicio `Spooler` de Windows si está bloqueado.
3. Pulse **Actualizar dispositivos** en `/tester`.
4. Verifique que el driver sea x64 y pueda imprimir una página de prueba.

Para serial, compruebe en el Administrador de dispositivos si aparece `COM3`,
`COM4`, etc., y cierre programas que mantengan el puerto abierto.

## La impresión de Windows no sale

- Seleccione el nombre exacto devuelto por `/v1/printers`.
- Compruebe que el driver acepte trabajos RAW.
- Vacíe trabajos atascados en la cola.
- Pruebe primero sin comandos específicos de marca.

## La impresora TCP no responde

```powershell
Test-NetConnection 192.168.1.50 -Port 9100
```

Revise IP, VLAN, firewall y puerto configurado. El agente agota la conexión tras
5 segundos.

## La gaveta no abre

1. Confirme que está conectada a la impresora correcta.
2. Use **Probar gaveta** en `/tester`.
3. Verifique que la respuesta indique
   `cashDrawerOpenRequested: true`.
4. Confirme compatibilidad ESC/POS y pin de gaveta.
5. Pruebe el driver RAW; algunos drivers gráficos filtran comandos ESC/POS.

El comando actual es `ESC p 0 25 250`. Algunos modelos requieren pin 1 u otros
tiempos; esos valores todavía no son configurables.

## Logs

```powershell
Get-ChildItem "C:\ProgramData\Cuadra ERP\Cuadra POS Agent\logs"
Get-Content "C:\ProgramData\Cuadra ERP\Cuadra POS Agent\logs\agent.log*" -Tail 100
```

Para más detalle cambie temporalmente `logging.level` a `debug` y reinicie el
servicio. Evite compartir logs sin revisar datos sensibles.
