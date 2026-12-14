# Android Latency Validation Runbook

Este documento describe el flujo que usamos para validar DroidScreen en la
tablet Android contra la app de macOS instalada y firmada. La idea es poder
repetir la prueba sin depender de memoria: compilar, instalar, abrir, capturar
pantalla, validar que no haya pantalla negra, y leer las metricas de latencia y
calidad.

## Objetivo

Validar una build end-to-end con:

- Desktop macOS instalado como `/Applications/DroidScreen.app`.
- `.app` firmada con identidad estable para conservar permisos de macOS/TCC.
- APK instalado en la tablet via `adb`.
- Conexion por USB usando `adb forward`.
- Capturas de pantalla adb en varios momentos del flujo.
- Analisis de capturas para detectar pantalla negra o imagen en blanco.
- Logs y metricas de latencia, FPS, errores de feed y calidad bajo movimiento.

## Prerrequisitos

- macOS con Xcode Command Line Tools, CMake y `codesign`.
- Android SDK disponible, normalmente en `~/Library/Android/sdk`.
- JDK disponible. En esta Mac se uso `JAVA_HOME=/Applications/PyCharm.app/Contents/jbr/Contents/Home` cuando no habia JDK global.
- Tablet conectada por USB con USB debugging activo.
- `adb devices` debe mostrar la tablet en estado `device`.
- Permisos de Screen Recording para la app firmada de desktop.

Para firma estable en macOS, configurar:

```bash
mkdir -p ~/.config/droidscreen
$EDITOR ~/.config/droidscreen/build.env
```

Ejemplo:

```bash
export DROIDSCREEN_CODESIGN_IDENTITY="Apple Development: your@email.com (TEAMID)"
```

Si no se configura `DROIDSCREEN_CODESIGN_IDENTITY`, `scripts/build_macos.sh`
firma ad-hoc (`-`). Eso sirve para pruebas rapidas, pero puede romper permisos
de Screen Recording entre rebuilds porque la identidad de codigo no es estable.

## Flujo Automatizado

El flujo completo esta en:

```bash
scripts/validate_android_latency.sh
```

Ejecucion recomendada:

```bash
JAVA_HOME=/Applications/PyCharm.app/Contents/jbr/Contents/Home \
ANDROID_HOME=$HOME/Library/Android/sdk \
ANDROID_SDK_ROOT=$HOME/Library/Android/sdk \
RUNS=1 \
RUN_SECONDS=30 \
./scripts/validate_android_latency.sh
```

Para una validacion completa de estabilidad, usar:

```bash
JAVA_HOME=/Applications/PyCharm.app/Contents/jbr/Contents/Home \
ANDROID_HOME=$HOME/Library/Android/sdk \
ANDROID_SDK_ROOT=$HOME/Library/Android/sdk \
RUNS=3 \
RUN_SECONDS=30 \
./scripts/validate_android_latency.sh
```

El script:

1. Compila Android con `./gradlew :app:assembleDebug`.
2. Compila macOS con `./scripts/build_macos.sh`.
3. Firma el bundle macOS usando `DROIDSCREEN_CODESIGN_IDENTITY`.
4. Instala la app firmada en `/Applications/DroidScreen.app`.
5. Verifica firma con `codesign --verify --deep --strict --verbose=2`.
6. Instala el APK en la tablet con `adb install --no-streaming -r`.
7. Configura `adb forward tcp:38271 tcp:38271`.
8. Limpia logcat.
9. Lanza la app Android.
10. Toma captura de la pantalla de espera.
11. Lanza `/Applications/DroidScreen.app/Contents/MacOS/droidscreen_desktop`.
12. Activa la escena de validacion con ventana real en movimiento.
13. Espera handshake y primeras metricas `lat feed=`.
14. Toma capturas a 5s, 20s y al final.
15. Analiza cada PNG para detectar pantalla negra/blanca.
16. Copia logs de desktop y logcat.
17. Parse metrics y guarda artefactos.

Los artefactos quedan en:

```bash
/tmp/droidscreen-validation/moonlight-port-YYYYMMDD-HHMMSS/run-N/
```

Archivos importantes:

- `01-waiting.png`: app Android esperando conexion.
- `02-active-5s.png`: stream activo despues de unos segundos.
- `03-active-20s.png`: stream activo con ventana en movimiento.
- `04-active-final.png`: captura final.
- `*.analysis`: analisis de luminancia, varianza, `non_black` y `blockiness`.
- `logcat.txt`: logs Android.
- `desktop.log`: stdout/stderr del desktop lanzado por el script.
- `desktop-debug.log`: log persistente de DroidScreen desktop.
- `metrics.txt`: resumen parseado.

## Validacion por Wi-Fi

La tablet se anuncia por mDNS (`_droidscreen._tcp`) y la Mac la encuentra sola.
La primera vez hay que emparejarlas: menu de DroidScreen -> "Wi-Fi tablets" ->
"<tablet> (pair)" y tocar "Allow" en la tablet. Despues la app se conecta sola.

Para pruebas automatizadas, la app de Mac acepta:

```bash
droidscreen_desktop --wifi [nombre|id]     # solo Wi-Fi, aunque haya cable
droidscreen_desktop --wifi -DroidScreenFPS 60   # -Clave valor pisa NSUserDefaults sin guardarlo
```

El cable puede quedar conectado: el stream va por Wi-Fi y `adb` solo se usa
para logs y capturas. Variables del script:

| Variable | Default | Uso |
|---|---|---|
| `TRANSPORT` | `usb` | `wifi` para streamear por la red (requiere tablet emparejada) |
| `WIFI_TABLET` | vacio | nombre o id de la tablet; vacio = cualquiera emparejada |
| `EXTRA_DESKTOP_ARGS` | vacio | p. ej. `"-DroidScreenFPS 60 -DroidScreenMinIdleFPS 10"` |
| `VALIDATION_SCENE` | `1` | `0` = escritorio quieto (mide costo en reposo) |
| `BURST_EVERY` | `0` | mueve el cursor cada N s y mide la latencia de "despertar" |
| `MAX_P50_MS` | `35` | límite de `cap_submit_p50` |
| `MAX_P95_MS` | `45` | límite de `cap_submit_p95` |
| `MIN_SUBMIT_FPS` | `0` | mínimo de la mediana de envíos a GPU por segundo en pruebas con movimiento continuo |
| `SKIP_BUILD` | `0` | `1` = no recompilar (iteraciones rapidas) |
| `DROIDSCREEN_BUILD_DIR` | `build-macos.noindex` | directorio de build de macOS |

Ejemplo:

```bash
DROIDSCREEN_BUILD_DIR=$PWD/build-macos-wireless SKIP_BUILD=1 SKIP_INSTALL=1 \
SKIP_MACOS_INSTALL=1 TRANSPORT=wifi RUNS=3 RUN_SECONDS=30 \
EXTRA_DESKTOP_ARGS="-DroidScreenFPS 60" ./scripts/validate_android_latency.sh
```

Metricas en `metrics.txt`: `cap_submit_p95`/`cap_submit_max`, `skipped_max`
(frames salteados esperando keyframe tras una perdida), `desk_rtt_max`,
`vt_enc_ms_p50` (encode puro de VideoToolbox), `mac_cpu_p50` y `android_cpu`
(% de un nucleo), y `wake_p50`/`wake_max` con `BURST_EVERY`.

Referencia histórica anterior al front buffer, con otros puntos de medición (POCO Pad, Wi-Fi 6 a 5 GHz, M3 Pro, 2560x1600 HiDPI, 60 fps HEVC):

```text
release_p50=30.5 release_p95=33.0 release_max=34.2 render_fps_p50=56.8
feed_errors_max=0 mac_cpu_p50=5% android_cpu=50% (movimiento) / 19% (quieta)
```

## Flujo Manual Equivalente

Usar este flujo cuando se quiera depurar paso a paso.

### 1. Compilar Android

```bash
cd android
JAVA_HOME=/Applications/PyCharm.app/Contents/jbr/Contents/Home \
ANDROID_HOME=$HOME/Library/Android/sdk \
ANDROID_SDK_ROOT=$HOME/Library/Android/sdk \
./gradlew :app:assembleDebug
cd ..
```

APK esperado:

```bash
android/app/build/outputs/apk/debug/app-debug.apk
```

### 2. Compilar y firmar macOS

```bash
./scripts/build_macos.sh
```

Bundle esperado:

```bash
build-macos.noindex/desktop/macos/droidscreen_desktop.app
```

### 3. Instalar la `.app` firmada en `/Applications`

Cerrar cualquier instancia anterior:

```bash
pkill -f /Applications/DroidScreen.app/Contents/MacOS/droidscreen_desktop || true
```

Instalar:

```bash
rm -rf /Applications/DroidScreen.app
/usr/bin/ditto build-macos.noindex/desktop/macos/droidscreen_desktop.app /Applications/DroidScreen.app
xattr -dr com.apple.quarantine /Applications/DroidScreen.app 2>/dev/null || true
codesign --verify --deep --strict --verbose=2 /Applications/DroidScreen.app
```

Verificar identidad si hace falta:

```bash
codesign -dv --verbose=4 /Applications/DroidScreen.app 2>&1 | sed -n '1,20p'
```

La app que se debe abrir para pruebas es:

```bash
/Applications/DroidScreen.app/Contents/MacOS/droidscreen_desktop
```

No usar directamente el bundle dentro de `build-macos.noindex` para pruebas de permisos,
porque el objetivo es conservar una identidad estable en `/Applications`.

### 4. Instalar APK en la tablet

```bash
adb devices
adb install --no-streaming -r android/app/build/outputs/apk/debug/app-debug.apk
```

### 5. Preparar conexion USB

DroidScreen Android escucha en la tablet. El desktop se conecta a localhost en
la Mac mediante forward:

```bash
adb forward --remove tcp:38271 2>/dev/null || true
adb forward tcp:38271 tcp:38271
```

### 6. Abrir la app Android

```bash
adb logcat -c
adb shell am force-stop com.droidscreen.app || true
adb shell am start -n com.droidscreen.app/.MainActivity
sleep 2
adb shell pidof com.droidscreen.app
```

Captura de espera:

```bash
mkdir -p /tmp/droidscreen-manual
adb exec-out screencap -p > /tmp/droidscreen-manual/01-waiting.png
```

### 7. Abrir desktop firmado

Para validacion con escena automatica y ventana real moviendose:

```bash
DROIDSCREEN_VALIDATION_SCENE=1 \
DROIDSCREEN_VALIDATION_HELPER_PATH="$PWD/build-macos.noindex/desktop/macos/droidscreen_validation_scene_helper" \
/Applications/DroidScreen.app/Contents/MacOS/droidscreen_desktop \
  --port 38271 \
  > /tmp/droidscreen-manual/desktop.log 2>&1
```

Para uso manual sin escena de validacion, abrir:

```bash
/Applications/DroidScreen.app/Contents/MacOS/droidscreen_desktop --port 38271
```

La app crea el display virtual, captura con ScreenCaptureKit, codifica, y envia
el stream a la tablet por el tunnel USB.

### 8. Tomar capturas del flujo

En otra terminal:

```bash
sleep 5
adb exec-out screencap -p > /tmp/droidscreen-manual/02-active-5s.png

sleep 15
adb exec-out screencap -p > /tmp/droidscreen-manual/03-active-20s.png

sleep 10
adb exec-out screencap -p > /tmp/droidscreen-manual/04-active-final.png
```

Abrir las capturas y validar visualmente:

- No debe verse negra.
- Debe verse el contenido del display virtual.
- En validacion, debe verse la ventana `DroidScreen Motion` moviendose.
- No debe haber pixelacion fuerte al mover ventanas.

## Metricas Que Hay Que Mirar

### Wi-Fi de baja latencia en macOS

Con el mismo canal, códec, resolución y escena, medir primero con el ajuste
desactivado y repetir con **Settings → General → Low-latency Wi-Fi**. La
autorización inicial de macOS se explica en [BUILD.md](BUILD.md).

- Durante el stream por Wi-Fi, verificar `[WiFiLatency] Active` en el Mac y
  `desktop AWDL pause confirmed=1` en logcat. El panel de estadísticas de la
  tablet muestra la confirmación junto al p95 de red. Android solicita el
  bloqueo Wi-Fi únicamente mientras la sesión usa la red inalámbrica.
- Comparar `send_recv_p95`, `cap_submit_p95`, `submit_gap_p95` y
  `submit_gap_max`. El último incluye cortes aislados invisibles en el p95.
- Verificar con `ifconfig awdl0` que la interfaz inicialmente activa se
  restaure al desconectar o salir. Si se interrumpe la comunicación con el
  servicio, el permiso temporal vence a los cinco segundos sin renovación.
  Una sesión USB no debe pausar AWDL ni tomar el bloqueo Wi-Fi.

### Front buffer y rotación

- Comparar `sf-5s.txt` y `sf-20s.txt` durante movimiento. Buscar `DroidScreenFront`,
  composición DEVICE, mismo ID de buffer y número de frame, RGBA sin compresión.
  Si el fabricante omite estos campos no se puede confirmar el bypass.
- En `adb logcat -s DroidScreenGL`, verificar que `draws` avance y que
  `transactions=1` mientras no cambie la orientación. `busyRetries` cuenta
  sondeos con la GPU ocupada. `texture_drops_max` cuenta los frames descartados
  por una textura pendiente o reemplazados antes del dibujo con la GPU ocupada. `releaseToGpuMeanUs` mide desde la salida
  del decoder hasta la señal de la fence anterior, observada al próximo dibujo.
- Con rotación automática activa, girar 180° en espera y durante una sesión.
  Comprobar un escritorio estático, movimiento, toques en las cuatro esquinas
  y el Deck. El cambio de transform puede sumar una transacción.
- `submit_gap` mide el intervalo en ms entre envíos consecutivos a GL durante
  movimiento. Se reinicia al recibir un frame de reposo. A 60 FPS buscar
  intervalos cercanos a 16,7 ms y revisar el máximo aun si el promedio es bueno.
- `send_recv` incluye la escritura TCP del Mac, la red y la recepción del
  paquete completo en Android. Se calcula por frame con los relojes alineados.
  Para separar esos picos del decoder, comparar con `feed_out` y con pings
  simultáneos al router y a la tablet. Los p50 y p95 del resumen son medianas
  ponderadas de las ventanas de dos segundos.
- `cap_submit`, `send_submit` y `recv_submit` terminan al enviar el dibujo
  con glFlush. `submit_fps_p50` cuenta esos envíos. `feed_errors_max` debería
  ser cero. Para medir latencia visible y tearing usar una cámara rápida con
  el mismo contador y punto de pantalla en ambas pruebas.

Desktop emite lineas de calidad:

```text
[quality] fps=66.3 kbps=8310 frame=129.2kb delta=124.7kb key=493.6kb motion=3.51 bits_per_motion=37116 budget=250.0kb
```

Campos:

- `fps`: FPS codificado/enviado por desktop.
- `kbps`: bitrate real observado.
- `frame`: kbits promedio por frame.
- `delta`: kbits promedio en P-frames.
- `key`: kbits promedio en keyframes.
- `motion`: diferencia promedio de luminancia entre frames capturados.
- `bits_per_motion`: bits disponibles normalizados por movimiento.
- `budget`: kbits/frame teoricos segun bitrate configurado y FPS objetivo.

Si `motion` sube y `bits_per_motion` cae fuerte al mismo tiempo que se ve
pixelacion, el problema es presion de compresion/bitrate. Si hay pixelacion con
`feed_errors` o backlog, investigar decoder/transporte. Si aparece pantalla
negra, mirar las capturas `*.analysis` y logs de handshake/decoder.

Las capturas generan analisis como:

```text
mean=49.83 variance=1656.66 non_black=0.9998 blockiness=0.208
```

Campos:

- `mean`: luminancia media.
- `variance`: varianza de imagen.
- `non_black`: proporcion de pixeles no negros.
- `blockiness`: indicador aproximado de bordes en grilla 16x16.

Para pantalla negra/blanca, el script falla si `mean`, `variance` o
`non_black` estan fuera de umbral.

## Criterio De Aceptacion Practico

Para una corrida buena:

- Las 3 capturas activas deben ser visibles.
- `non_black` debe estar alto, normalmente cerca de `1.0000`.
- `feed_errors_max` debe ser `0`.
- `submit_fps_p50` debe estar estable para el modo probado.
- `cap_submit_p50` debe ser lo mas bajo posible sin romper imagen.
- Bajo movimiento, deben existir P-frames reales: `delta` debe ser no-cero y
  `key` solo debe aparecer periodicamente.
- No debe haber pantalla negra al reconectar.

## Problemas Comunes

### Pantalla negra en tablet

Revisar:

```bash
cat /tmp/droidscreen-validation/.../run-1/*.analysis
rg -n "handshake|decoder|configure|lat feed|feed_errors" /tmp/droidscreen-validation/.../run-1/logcat.txt
```

Tambien confirmar que la app abierta sea `/Applications/DroidScreen.app`, no un
bundle temporal sin permisos.

### macOS pide permisos otra vez

Confirmar firma estable:

```bash
codesign -dv --verbose=4 /Applications/DroidScreen.app 2>&1 | rg "Authority|TeamIdentifier|Identifier"
```

Si esta ad-hoc, configurar `DROIDSCREEN_CODESIGN_IDENTITY` y reinstalar la app
en `/Applications`.

### No conecta

Revisar:

```bash
adb devices
adb forward --list
adb shell pidof com.droidscreen.app
```

Recrear el forward:

```bash
adb forward --remove tcp:38271 2>/dev/null || true
adb forward tcp:38271 tcp:38271
```

### Pixelacion al mover ventanas

Mirar `desktop-debug.log`:

```bash
rg -n "\[quality\]" /tmp/droidscreen-validation/.../run-1/desktop-debug.log
```

La senal esperada despues del fix es:

- NALs H.264 tipo IDR al inicio y luego P-frames.
- `delta` no-cero.
- `submit_fps_p50` estable.
- `feed_errors_max=0`.

Si `delta=0.0kb` durante toda la corrida y `key` aparece en todos los frames,
el encoder esta comportandose como intra-only; eso produce mayor bitrate por
frame, menor FPS y peor calidad bajo movimiento.
