/// Normaliza el teléfono de un cliente para WhatsApp usando el indicativo
/// configurado en la tienda.
///
/// Regla: siempre se usa el indicativo de la configuración del restaurante.
/// Si el número ya lo trae, no se duplica.
String? whatsappNumberForCustomer(
  String customerPhone, {
  required String restaurantCountryCode,
}) {
  var digits = customerPhone.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;

  // Normaliza prefijo internacional 00... -> ...
  if (digits.startsWith('00')) {
    digits = digits.substring(2);
  }

  final countryDigits =
      restaurantCountryCode.replaceAll(RegExp(r'\D'), '');
  if (countryDigits.isEmpty) return digits.length >= 7 ? digits : null;

  if (digits.startsWith(countryDigits)) {
    return digits.length >= countryDigits.length + 7 ? digits : null;
  }

  // Si el número comienza con 0 local (ej. 0300...), quitar ceros iniciales
  // antes de anteponer el indicativo de la tienda.
  digits = digits.replaceFirst(RegExp(r'^0+'), '');
  if (digits.isEmpty) return null;

  final normalized = '$countryDigits$digits';
  return normalized.length >= 7 ? normalized : null;
}
