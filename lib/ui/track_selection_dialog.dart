import 'package:flutter/material.dart';

import '../domain/models.dart';
import 'theme.dart';

class TrackSelectionDialog extends StatefulWidget {
  const TrackSelectionDialog({super.key, required this.playlist});
  final MusicPlaylist playlist;

  @override
  State<TrackSelectionDialog> createState() => _TrackSelectionDialogState();
}

class _TrackSelectionDialogState extends State<TrackSelectionDialog> {
  late final Set<int> selected;
  late final List<int> available;

  @override
  void initState() {
    super.initState();
    available = [
      for (var i = 0; i < widget.playlist.tracks.length; i++)
        if (widget.playlist.tracks[i].canDownload) i,
    ];
    selected = available.toSet();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.playlist.tracks;
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Elige las canciones',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                widget.playlist.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Palette.muted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${selected.length} seleccionadas',
                      style: const TextStyle(color: Palette.muted),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (selected.length == available.length) {
                        selected.clear();
                      } else {
                        selected.addAll(available);
                      }
                    }),
                    child: Text(
                      selected.length == available.length
                          ? 'Quitar selección'
                          : 'Seleccionar todas',
                    ),
                  ),
                ],
              ),
              const Divider(),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return CheckboxListTile(
                      key: ValueKey('select-track-$index'),
                      value: selected.contains(index),
                      onChanged: !track.canDownload
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                selected.add(index);
                              } else {
                                selected.remove(index);
                              }
                            }),
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        track.canDownload
                            ? track.artist
                            : 'No disponible para descargar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, [
                            for (var i = 0; i < tracks.length; i++)
                              if (selected.contains(i)) tracks[i],
                          ]),
                    child: const Text('Descargar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
