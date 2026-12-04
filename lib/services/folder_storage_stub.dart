import 'dart:typed_data';

abstract class FolderStorage {
  String get path;
  Future<void> write(String name, Uint8List bytes);
}

Future<FolderStorage> createDownloadFolder(String title) async {
  throw StateError(
    'Usa la app de Android o escritorio para guardar las canciones en una carpeta.',
  );
}
