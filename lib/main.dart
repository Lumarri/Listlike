import 'package:flutter/material.dart';

import 'state/app_controller.dart';
import 'ui/app_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = await AppController.load();
  runApp(ListlikeApp(controller: app));
}

class ListlikeApp extends StatelessWidget {
  const ListlikeApp({super.key, required this.controller});
  final AppController controller;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Listlike · Tu música, contigo',
    debugShowCheckedModeBanner: false,
    theme: listlikeTheme(),
    home: AppShell(app: controller),
  );
}
