import 'package:flutter/widgets.dart';

Widget fileImage(String path, {double? width, double? height, BoxFit? fit, Widget Function(BuildContext, Object, StackTrace?)? errorBuilder}) {
  return Image.network(path, width: width, height: height, fit: fit, errorBuilder: errorBuilder);
}
