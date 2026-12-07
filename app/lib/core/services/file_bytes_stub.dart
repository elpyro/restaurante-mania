import 'dart:typed_data';
import 'package:http/http.dart' as http;

Future<Uint8List> readFileBytes(String path) async {
  // En web, image_picker devuelve blob:/data: URLs; se leen por fetch.
  final uri = Uri.tryParse(path);
  if (uri == null) {
    throw UnsupportedError('Ruta de archivo no válida.');
  }
  final res = await http.get(uri);
  if (res.statusCode >= 200 && res.statusCode < 300) {
    return res.bodyBytes;
  }
  throw UnsupportedError('No se pudo leer el archivo en web.');
}
