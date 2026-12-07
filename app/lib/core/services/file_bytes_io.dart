import 'dart:io';
import 'dart:typed_data';

Future<Uint8List> readFileBytes(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw const FileSystemException('No se encontró el archivo seleccionado.');
  }
  return file.readAsBytes();
}
