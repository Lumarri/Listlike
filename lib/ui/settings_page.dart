import 'package:flutter/material.dart';

import '../domain/models.dart';
import '../state/app_controller.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.app, required this.onMessage});
  final AppController app;
  final void Function(String) onMessage;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool updating = false;

  Future<void> update() async {
    setState(() => updating = true);
    try {
      widget.onMessage(await widget.app.downloader.engine.update());
    } catch (e) {
      widget.onMessage(
        e is StateError
            ? e.message.toString()
            : 'No se pudo actualizar. Revisa tu conexión.',
      );
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  Widget panel(Widget child) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 18),
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: Palette.surface,
      border: Border.all(color: Palette.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Material(color: Palette.surface, child: child),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Ajustes',
        style: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w700,
          letterSpacing: -1,
        ),
      ),
      const SizedBox(height: 9),
      const Text(
        'Configura tus descargas y tu biblioteca.',
        style: TextStyle(color: Palette.muted),
      ),
      const SizedBox(height: 28),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Formato de audio',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Para las descargas de las plataformas musicales.',
                    style: TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                  const SizedBox(height: 14),
                  for (final format in ['mp3', 'm4a', 'wav'])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        format.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        switch (format) {
                          'mp3' => '320 kb/s · Compatible con casi cualquier reproductor',
                          'wav' => 'PCM · 16 bits · 44,1 kHz · Estéreo · Archivos más grandes',
                          _ => 'Conserva el M4A disponible; convierte si hace falta',
                        },
                        style: const TextStyle(
                          fontSize: 11,
                          color: Palette.muted,
                        ),
                      ),
                      selected: widget.app.audioFormat == format,
                      trailing: Icon(
                        widget.app.audioFormat == format
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: Palette.green,
                        size: 21,
                      ),
                      onTap: () async {
                        await widget.app.setAudioFormat(format);
                        if (mounted) setState(() {});
                      },
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'La calidad de origen depende del audio disponible. WAV ocupa unos 10 MB por minuto; convertirlo no recupera calidad perdida.',
                    style: TextStyle(fontSize: 11, color: Palette.muted),
                  ),
                ],
              ),
            ),
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Un enlace y listo',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  for (final source in MusicSource.values.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SourceIcon(source, size: 23),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  source.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  source == MusicSource.youtube
                                      ? 'Playlists públicas y vídeos. El audio sale de YouTube.'
                                      : source == MusicSource.spotify
                                      ? 'Listas públicas de menos de 100 canciones. Se buscan coincidencias de audio en YouTube.'
                                      : 'Listas públicas. Se buscan coincidencias de audio en YouTube.',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Palette.muted,
                                    height: 1.6,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Text(
                    'Las coincidencias pueden ser otra versión. Si una canción no está disponible o no coincide lo suficiente, se omite y se indica en el resultado.',
                    style: TextStyle(
                      fontSize: 11,
                      color: Palette.muted,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Dónde se guarda',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Descargas / Listlike',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Palette.green,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Cada playlist se guarda en su propia carpeta. Las canciones quedan disponibles una por una, con nombres numerados y su orden. Mantén la app abierta mientras descarga.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.7,
                      color: Palette.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await widget.app.downloader.engine.openDownloads();
                      } catch (e) {
                        widget.onMessage(
                          e is StateError
                              ? e.message.toString()
                              : 'Abre Descargas en tu gestor de archivos.',
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: const Text('Abrir Descargas'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Si un enlace deja de funcionar',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Puedes actualizar el motor incluido sin configurar ninguna cuenta.',
              style: TextStyle(fontSize: 12, color: Palette.muted, height: 1.6),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: updating ? null : update,
              icon: updating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.system_update_alt_rounded, size: 17),
              label: Text(
                updating ? 'Actualizando…' : 'Actualizar motor de descarga',
              ),
            ),
            const SizedBox(height: 25),
            const Text(
              'Listlike 1.1.0 · Android 10 o superior\nEl motor musical está incluido en el APK. La versión web es una vista previa de la interfaz.',
              style: TextStyle(fontSize: 11, color: Palette.muted, height: 1.8),
            ),
          ],
        ),
      ),
    ],
  );
}
