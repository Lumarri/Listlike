import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:listlike/main.dart';
import 'package:listlike/state/app_controller.dart';
import 'package:listlike/ui/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('DM Sans')
      ..addFont(rootBundle.load('assets/fonts/DMSans.ttf'));
    await fonts.load();
  });
  testWidgets('desktop library filters, searches and preserves favorites', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = AppController();
    addTearDown(app.dispose);
    await tester.pumpWidget(ListlikeApp(controller: app));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistCard), findsNWidgets(4));
    await tester.tap(find.byTooltip('Añadir a favoritos').first);
    await tester.pumpAndSettle();
    expect(app.playlists.where((p) => p.favorite).length, 2);
    await tester.enterText(find.byType(TextField).first, 'enfoque');
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistCard), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Borrar búsqueda'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Spotify'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistCard), findsNothing);
    expect(find.text('Tu espacio para Spotify'), findsOneWidget);
  });

  for (final size in [const Size(960, 650), const Size(1440, 720)]) {
    testWidgets('desktop stays usable in a short window $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = AppController();
      addTearDown(app.dispose);
      await tester.pumpWidget(ListlikeApp(controller: app));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Ajustes').first);
      await tester.tap(find.text('Ajustes').first);
      await tester.pumpAndSettle();
      expect(find.text('Formato de audio'), findsOneWidget);
      expect(find.text('Guardar conexiones'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 390.0, 768.0]) {
    testWidgets('responsive navigation and playlist details at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = AppController();
      addTearDown(app.dispose);
      await tester.pumpWidget(ListlikeApp(controller: app));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      final card = find.byType(PlaylistCard).first;
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Descargar playlist'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Tu biblioteca.'), findsOneWidget);
      await tester.tap(find.text('Favoritos').last);
      await tester.pumpAndSettle();
      expect(find.text('Tus imprescindibles.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Descargas').last);
      await tester.pumpAndSettle();
      expect(find.text('Tu próxima escapada empieza aquí'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Ajustes').last);
      await tester.pumpAndSettle();
      expect(find.text('Formato de audio'), findsOneWidget);
      expect(find.text('Guardar conexiones'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
