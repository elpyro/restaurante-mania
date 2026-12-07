import 'dart:io';
import 'package:flutter/widgets.dart';

Widget fileImage(String path, {double? width, double? height, BoxFit? fit, Widget Function(BuildContext, Object, StackTrace?)? errorBuilder}) {
  if (path.startsWith('blob:') || path.startsWith('data:')) {
    return Image.network(path, width: width, height: height, fit: fit, errorBuilder: errorBuilder);
  }
  return Image.file(File(path), width: width, height: height, fit: fit, errorBuilder: errorBuilder);
}
