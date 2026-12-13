// Run: flutter test tool/preview_test.dart --update-goldens
// Produces real Flutter-rendered previews without requiring a browser helper.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:listlike/main.dart';
import 'package:listlike/state/app_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('DM Sans')
      ..addFont(rootBundle.load('assets/fonts/DMSans.ttf'));
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  for (final entry in {
    'desktop': const Size(1440, 1000),
    'mobile': const Size(390, 844),
    'detail': const Size(390, 844),
    'selection': const Size(390, 844),
    'settings': const Size(390, 844),
    'import': const Size(390, 844),
    'downloads': const Size(390, 844),
  }.entries) {
    testWidgets('render ${entry.key}', (tester) async {
      tester.view.physicalSize = entry.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = AppController();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('preview'),
          child: ListlikeApp(controller: app),
        ),
      );
      await tester.runAsync(() async {
        final context = tester.element(find.byType(MaterialApp));
        await Future.wait(
          app.playlists.map((p) => precacheImage(AssetImage(p.cover), context)),
        );
      });
      await tester.pumpAndSettle();
      if (entry.key == 'settings') {
        await tester.tap(find.text('Ajustes').last);
        await tester.pumpAndSettle();
      }
      if (entry.key == 'import') {
        await tester.tap(find.text('Importa tu música'));
        await tester.pumpAndSettle();
      }
      if (entry.key == 'downloads') {
        await tester.tap(find.text('Descargas').last);
        await tester.pumpAndSettle();
      }
      if (entry.key == 'detail' || entry.key == 'selection') {
        await tester.tap(find.text('Un domingo sin prisa').first);
        await tester.pumpAndSettle();
      }
      if (entry.key == 'selection') {
        await tester.tap(find.text('Descargar playlist'));
        await tester.pumpAndSettle();
      }
      await expectLater(
        find.byKey(const Key('preview')),
        matchesGoldenFile('../screenshots/listlike-${entry.key}.png'),
      );
    });
  }
}
