# Listlike

**Tu música, organizada a tu manera.** Listlike es una aplicación de código abierto para importar playlists públicas, reproducirlas y guardar canciones individuales en Android.

[Descargar para Android](https://github.com/Lumarri/Listlike/releases/latest) · [Cómo usarla](#instalar-y-usar) · [Plataformas compatibles](#plataformas) · [Código y desarrollo](#desarrollo)

Importa un enlace de Spotify, YouTube Music o Deezer, elige las canciones y guárdalas en una carpeta. La aplicación incluye el motor de descarga: no necesitas configurar claves ni un servidor.

## Capturas

Vistas generadas con Flutter usando las colecciones de muestra incluidas en la aplicación.

| Biblioteca | Importar playlist | Tu música |
| :---: | :---: | :---: |
| <img src="screenshots/listlike-mobile.png" width="230" alt="Biblioteca de Listlike"> | <img src="screenshots/listlike-import.png" width="230" alt="Ventana para importar una playlist"> | <img src="screenshots/listlike-detail.png" width="230" alt="Detalle de una playlist"> |
| **Selecciona qué guardar** | **Consulta tus descargas** | **Elige el formato** |
| <img src="screenshots/listlike-selection.png" width="230" alt="Selección de canciones para descargar"> | <img src="screenshots/listlike-downloads.png" width="230" alt="Pantalla de descargas"> | <img src="screenshots/listlike-settings.png" width="230" alt="Ajustes de audio"> |

<details>
<summary>Ver la interfaz de escritorio</summary>

![Biblioteca en una ventana de escritorio](screenshots/listlike-desktop.png)

</details>

## Instalar y usar

Descarga el APK desde [Releases](https://github.com/Lumarri/Listlike/releases/latest) e instálalo en Android 10 o superior, ARM64. Es un APK de prueba con firma de desarrollo. Si estás descargando con una versión anterior, deja terminar la descarga antes de instalar la actualización.

1. Copia el enlace desde Compartir en la aplicación de música.
2. Pégalo en Listlike y revisa las canciones.
3. Pulsa **Descargar playlist**, elige las canciones y confirma. Cada canción se guarda en una carpeta de la playlist dentro de **Descargas / Listlike**, en cuanto termina.

En Android puedes pausar y reanudar la descarga activa desde la pantalla **Descargas** o desde la notificación. La pausa conserva el progreso mientras el proceso de descarga siga activo. Si Android detiene la app o se fuerza su cierre, los archivos terminados se conservan, pero una descarga parcial no se reanuda después de reiniciar la app. Una pausa prolongada también puede hacer que la fuente cierre la conexión.

La descarga activa puede continuar en segundo plano y muestra una notificación de progreso. En Android 13 o posterior, permite las notificaciones para verlas. Si fuerzas la detención de la app, Android interrumpe el proceso; las canciones ya guardadas se conservan. MP3 a **320 kb/s** es el formato inicial; puedes elegir M4A o WAV en Ajustes. WAV se guarda como PCM de 16 bits, 44,1 kHz y estéreo, y ocupa aproximadamente 10 MB por minuto. Se selecciona el mejor audio disponible antes de convertir a MP3. El bitrate de salida no recupera calidad que no exista en el original. La carpeta incluye las canciones numeradas, `playlist.m3u`, `fuentes.json` con la procedencia real de cada audio y `LEEME.txt` con las canciones omitidas y sus motivos. Las descargas incompletas muestran un aviso en la app.

Puedes reproducir una canción mientras se descarga una playlist. La resolución de audio usa una cola independiente y el reproductor Android recibe las cabeceras HTTP de la fuente. Cambiar de canción cancela la preparación anterior; si falla la reproducción, el botón de reproducir vuelve a preparar el audio para reintentar. La primera preparación necesita conexión y puede tardar mientras YouTube resuelve el enlace.

Cuando la fuente ofrece una imagen, Listlike intenta incrustar la portada de cada canción en MP3, M4A o WAV. También consulta [LRCLIB](https://lrclib.net/docs) sin solicitar claves y, si encuentra una letra sincronizada que coincide con el título, artista y duración, la incorpora al archivo. MP3 y WAV guardan letra sincronizada y texto; M4A guarda el texto, y además se guarda un archivo `.lrc` junto a la canción con la sincronización. La disponibilidad depende del catálogo y de los datos de la canción; algunos reproductores no muestran las etiquetas de WAV o la letra sincronizada incrustada. Si no se encuentra portada o letra, la canción se guarda igualmente. La búsqueda de letra se realiza en paralelo a la descarga y comparte título, artista y duración con LRCLIB.

## Plataformas

| Enlace | Lectura de la lista | Procedencia del audio |
| --- | --- | --- |
| YouTube / YouTube Music | Vista pública rápida; extractor incluido como alternativa, sin YouTube Data API | El vídeo público indicado |
| Spotify | Vista pública del enlace, sin iniciar sesión; menos de 100 canciones | Búsqueda de coincidencias en YouTube por título, artista y duración |
| Deezer | Catálogo público, con paginación | Búsqueda de coincidencias en YouTube por título, artista y duración |

Spotify y Deezer aportan la referencia de las canciones. El audio se busca en YouTube y puede ser otra versión. La app lo indica antes de descargar y registra el título y enlace del audio obtenido. Una coincidencia insuficiente se omite. Nunca se usan previews como canciones completas.

La vista pública de Spotify puede estar limitada a 100 canciones. Si devuelve 100, Listlike avisa y rechaza la importación para evitar presentar un extracto como una lista completa. Las playlists privadas o que exijan iniciar sesión no están implementadas. YouTube puede limitar o bloquear peticiones; la app informa del fallo. El motor se puede actualizar manualmente desde Ajustes.

El motor musical se entrega dentro del APK mediante [youtubedl-android](https://github.com/yausername/youtubedl-android), [yt-dlp](https://github.com/yt-dlp/yt-dlp) y FFmpeg. No se requiere servidor. El alcance de esta versión es Android; web, iOS y Windows conservan la interfaz, las muestras y la descarga de archivos directos, pero no incluyen el motor musical.

## Otras funciones

Biblioteca e historial locales, búsqueda, filtros, favoritos, ordenación, vista de lista/cuadrícula, reproductor, cola, progreso, cancelación y reintento. Se incluyen cuatro colecciones de muestra con doce piezas sintéticas originales. No son canciones de artistas de las plataformas.

JSON/M3U y archivos HTTPS directos siguen disponibles como función adicional; las plantillas están en `examples/`. En Android se convierten al formato elegido, al igual que las muestras. La búsqueda de coincidencias reutiliza resultados para canciones repetidas. Hasta tres canciones se preparan en paralelo en dispositivos con al menos cuatro núcleos; para WAV pueden convertirse hasta dos al mismo tiempo. Los WAV PCM de 16 bits, 44,1 kHz y estéreo y los M4A compatibles se guardan directamente sin conversión; cada archivo terminado se guarda inmediatamente. Si cancelas, se conservan las canciones ya guardadas. Admite hasta 500 canciones por lista, 100 MB por archivo de origen y 2 GB por archivo convertido. En escritorio los archivos directos mantienen su formato original y admiten 50 MB por archivo. La cola de playlists pendientes necesita que la app siga abierta; la playlist activa continúa en segundo plano.

## Desarrollo

El [repositorio público](https://github.com/Lumarri/Listlike) contiene el código fuente, los recursos y las pruebas bajo GPL-3.0. Puedes clonarlo, estudiarlo y modificarlo conforme a la licencia; el código fuente también acompaña cada versión publicada.

Flutter 3.47.7 / Dart 3.13.5. Android usa Java 17, API mínima 29, Maven Central y ABI ARM64. Las dependencias de Python, QuickJS y FFmpeg llegan con la biblioteca nativa. No hay campos ni ficheros de credenciales para Spotify o YouTube.

```sh
git clone https://github.com/Lumarri/Listlike.git
cd Listlike
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

La lectura inicial de páginas de YouTube se procesa fuera del hilo principal para mantener fluida la interfaz. Para las capturas reales de Flutter: `flutter test tool/preview_test.dart --update-goldens`. Para ejecutar en un teléfono conectado: `flutter run`. El APK usa firma de desarrollo; configura una firma propia para una distribución de producción.

Para comprobar descargas en paralelo, cancelación, archivos individuales, WAV, M4A y MP3 a 320 kb/s, instala `yt-dlp` en un entorno Python de desarrollo y ejecuta `python tool/verify_pipeline.py` con FFmpeg y ffprobe en PATH. La prueba usa únicamente muestras originales en un servidor local. Los tiempos medidos dependen de la red y del dispositivo.

Para verificar portadas y letras incrustadas en los tres formatos, instala Mutagen y ejecuta `python tool/verify_artwork.py` con FFmpeg y ffprobe en PATH. `python tool/verify_lyrics.py` comprueba la validación de coincidencias y la caché sin consultar servicios externos.

La implementación está en `lib/services/playlist_importer.dart`, `lib/services/youtube_catalog.dart`, `lib/services/download_service.dart`, `android/app/src/main/kotlin/app/listlike/listlike/PlaylistDownloader.kt` y `android/app/src/main/assets/listlike_engine.py`. Las pruebas cubren importación pública sin credenciales, listas incompletas, contrato del puente nativo, guardado automático, fallos parciales, cancelación, reintento de reproducción, cambios de canción durante la preparación y adaptación visual. El historial conserva la ruta guardada; no comprueba si el usuario mueve o borra el archivo posteriormente.

## Licencias y recursos

El código de esta versión se distribuye bajo GPL-3.0, compatible con la biblioteca Android incluida. Consulta `LICENSE` y `THIRD_PARTY_NOTICES.md`. El código fuente correspondiente acompaña el APK en Releases.

DM Sans utiliza SIL OFL, incluida en `assets/fonts/OFL.txt`. Las fotografías de Unsplash y sus enlaces originales están documentados en `tool/prepare_assets.py`. Las muestras de audio originales también se generan mediante ese script.
