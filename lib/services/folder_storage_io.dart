import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

abstract class FolderStorage {
  String get path;
  Future<void> write(String name, Uint8List bytes);
}

class DiskFolder implements FolderStorage {
  DiskFolder(this.directory);
  final Directory directory;
  @override
  String get path => directory.path;
  @override
  Future<void> write(String name, Uint8List bytes) async {
    if (name.contains('/') || name.contains(r'\')) {
      throw StateError('Nombre de archivo no válido.');
    }
    final file = File('${directory.path}${Platform.pathSeparator}$name');
    final temporary = File('${file.path}.part');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}

Future<FolderStorage> createDownloadFolder(String title) async {
  final base =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final name = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
      .trim()
      .replaceAll(RegExp(r'\.+$'), '');
  final folder = Directory(
    '${base.path}${Platform.pathSeparator}Listlike${Platform.pathSeparator}${name.isEmpty ? 'Playlist' : name.substring(0, name.length.clamp(0, 65))}-${DateTime.now().microsecondsSinceEpoch}',
  );
  await folder.create(recursive: true);
  return DiskFolder(folder);
}
