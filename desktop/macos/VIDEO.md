# Video de macOS a Android

El host entrega video SDR de 8 bits en H.264 o HEVC según el códec acordado
con la tablet. Sigue usando el protocolo de DroidScreen, su pantalla virtual,
su control de bitrate y la recuperación de cuadros clave a pedido.

## Captura

ScreenCaptureKit entrega NV12 de rango de video con matriz BT.709. El límite
de frecuencia deja 10 % de margen sobre el intervalo de la pantalla virtual
(7,5 ms para 120 Hz). El margen evita que dos relojes casi iguales supriman
actualizaciones. Cada muestra válida con imagen puede reemplazar la pendiente.
Las ocho superficies de ScreenCaptureKit forman un pool de reciclaje. Solo
hay espacio para una imagen pendiente y se retiene la última enviada para
refrescar la imagen en reposo.

A 120 Hz la pantalla virtual marca el ritmo. A 30 y 60 fps se elige la captura
más reciente para cada intervalo. Cuando el escritorio está quieto, los
reenvíos mantienen activo al decoder y se contabilizan por separado.

## VideoToolbox

El encoder requiere hardware y permite dos envíos pendientes en total
entre VideoToolbox y la cola de red. Acepta NV12 directamente, sin lectura
por CPU salvo que se active el diagnóstico de movimiento. En Apple Silicon
el reloj interno y el bitrate de sesión se multiplican por dos para conservar
el presupuesto de bits por cuadro. Los tiempos que recibe Android provienen
del reloj real de captura. El límite de ráfagas se calcula sobre 100 ms reales.
El QP mínimo de 16 limita el gasto en zonas simples y puede reducir el detalle
respecto de una codificación casi sin pérdida.

La implementación toma como referencia técnica el comportamiento de
[ScreenCaptureKit](https://github.com/LizardByte/Sunshine/blob/40ef152208e303c079636e892e5b269ef56e7481/src/platform/macos/sc_capture.mm)
y [VideoToolbox](https://github.com/LizardByte/Sunshine/blob/40ef152208e303c079636e892e5b269ef56e7481/src/platform/macos/vt_encoder.mm)
en Sunshine. No requiere instalar Sunshine ni incorpora su protocolo.

## Verificación

Ejecutar `scripts/test_video_pipeline.sh` para validar el intercambio de
superficies y la conversión de unidades de video con ASan y UBSan. Compilar
con `scripts/build_macos.sh`. Para la prueba física seguir
[la guía de latencia](../../docs/android-latency-validation.md).

En el log del Mac, `cap_fps` cuenta imágenes y `enc_fps` incluye reenvíos y
configuración. `wait_ms` mide la espera media desde captura hasta la llamada
al encoder y `enc_ms` mide desde esa llamada hasta la salida. Los reenvíos
cuentan como cero espera. Comparar en movimiento con `submit/s`, `submit_gap`
y `cap_submit` de Android. El envío a la GPU no mide cuándo se ilumina el panel.

## POCO Pad a 120 Hz

El perfil puede seleccionar 2560 × 1600 con HiDPI y 120 fps. Android evalúa
las capacidades de resolución y frecuencia de los decoders disponibles.
Verificar en el log que se negoció HEVC con el decoder de baja latencia y
que la pantalla virtual y la tablet funcionan a 120 Hz. El hilo de entrada
reserva un buffer mientras llega el próximo cuadro y lo libera con la sesión.

Para exigir simultáneamente una cadencia cercana a 120 y latencia de 20 ms,
usar `MIN_SUBMIT_FPS=119 MAX_P50_MS=20 MAX_P95_MS=20` en la validación con
movimiento continuo. Evaluar además el máximo y los intervalos entre envíos.
El umbral de fps no se aplica a una prueba de escritorio estático.
