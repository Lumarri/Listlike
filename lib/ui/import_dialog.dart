import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../domain/models.dart';
import '../services/playlist_importer.dart';
import '../state/app_controller.dart';
import 'theme.dart';
import 'widgets.dart';

class ImportDialog extends StatefulWidget {
  const ImportDialog({super.key, required this.app});
  final AppController app;
  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<ImportDialog> {
  final link = TextEditingController();
  bool loading = false;
  String? error;
  @override
  void dispose() {
    link.dispose();
    super.dispose();
  }

  Future<void> submit({bool file = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      MusicPlaylist? playlist;
      if (file) {
        final picked = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['json', 'm3u', 'm3u8'],
        );
        if (picked != null) {
          final length = await picked.length();
          if (length != null && length > 5 * 1024 * 1024) {
            throw const ImportFailure('El archivo supera los 5 MB.');
          }
          final bytes = await picked.readAsBytes();
          playlist = widget.app.importer.importText(
            utf8.decode(bytes),
            picked.name,
          );
        }
      } else {
        playlist = await widget.app.importer.importLink(link.text);
      }
      if (mounted && playlist != null) Navigator.pop(context, playlist);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is ImportFailure ? e.message : 'No se pudo abrir la playlist. Comprueba que sea pública y revisa tu conexión.';
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 510),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Palette.lightGreen,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.add_link_rounded,
                    color: Palette.green,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const Text(
              'Trae tus favoritas.',
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w700,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 9),
            const Text(
              'Copia el enlace de una playlist y dale un lugar en tu biblioteca.',
              style: TextStyle(color: Palette.muted, height: 1.6),
            ),
            const SizedBox(height: 23),
            TextField(
              controller: link,
              autofocus: true,
              enabled: !loading,
              keyboardType: TextInputType.url,
              onSubmitted: (_) => submit(),
              decoration: const InputDecoration(
                labelText: 'Enlace de la playlist',
                hintText: 'https://open.spotify.com/playlist/…',
                prefixIcon: Icon(Icons.link_rounded, size: 20),
              ),
            ),
            const SizedBox(height: 15),
            Wrap(
              spacing: 20,
              runSpacing: 12,
              children: [
                for (final source in MusicSource.values.take(3))
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SourceIcon(source, size: 15),
                      const SizedBox(width: 6),
                      Text(
                        source.label,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Palette.muted,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (error != null) ...[
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: Palette.raised,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      error!,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: Color(0xFFFFB4A4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: loading ? null : () => submit(),
                icon: loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_downward_rounded, size: 17),
                label: Text(
                  loading ? 'Leyendo playlist…' : 'Importar playlist',
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: loading ? null : () => submit(file: true),
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('Abrir archivo JSON o M3U'),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Sin cuentas ni configuración. Spotify y Deezer se usan como referencia; su audio se busca en YouTube y puede ser otra versión.',
              style: TextStyle(fontSize: 11, color: Palette.muted, height: 1.6),
            ),
          ],
        ),
      ),
    ),
  );
}
