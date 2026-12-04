import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:listlike/domain/models.dart';
import 'package:listlike/ui/track_selection_dialog.dart';

void main() {
  testWidgets('selects only chosen available tracks and keeps their order', (
    tester,
  ) async {
    final playlist = demoPlaylists().first;
    List<Track>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<List<Track>>(
                  context: context,
                  builder: (_) => TrackSelectionDialog(playlist: playlist),
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('3 seleccionadas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('select-track-1')));
    await tester.pumpAndSettle();
    expect(find.text('2 seleccionadas'), findsOneWidget);
    await tester.tap(find.text('Descargar'));
    await tester.pumpAndSettle();
    expect(result!.map((t) => t.id), [
      playlist.tracks[0].id,
      playlist.tracks[2].id,
    ]);
  });

  testWidgets('an empty selection cannot be submitted', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrackSelectionDialog(playlist: demoPlaylists().first),
        ),
      ),
    );
    await tester.tap(find.text('Quitar selección'));
    await tester.pumpAndSettle();
    expect(find.text('0 seleccionadas'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Descargar'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Seleccionar todas'));
    await tester.pumpAndSettle();
    expect(find.text('3 seleccionadas'), findsOneWidget);
  });
}
