import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/order.dart';
import '../models/restaurant_settings.dart';
import '../utils/formatters.dart';

/// Genera e imprime un recibo de compra sencillo en papel continuo de 80 mm.
///
/// La generación del PDF es pura (sin canales de plataforma) para poder
/// probarla sin un dispositivo; `printReceipt` es la única parte que abre el
/// diálogo de impresión del sistema.
class ReceiptPrintService {
  const ReceiptPrintService({
    required this.order,
    required this.settings,
    this.showCustomerPhone = true,
  });

  final Order order;
  final RestaurantSettings settings;
  final bool showCustomerPhone;

  static pw.TextStyle get _small =>
      const pw.TextStyle(fontSize: 8, color: PdfColors.grey700);
  static pw.TextStyle get _section => pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
      );

  static const PdfPageFormat _receiptFormat = PdfPageFormat(
    80 * PdfPageFormat.mm,
    297 * PdfPageFormat.mm,
    marginAll: 4 * PdfPageFormat.mm,
  );

  static Future<pw.ThemeData> _buildTheme() async {
    final fontData = await rootBundle.load('assets/fonts/Geist-Regular.ttf');
    final font = pw.Font.ttf(fontData);
    return pw.ThemeData.withFont(
      base: font,
      bold: font,
      italic: font,
      boldItalic: font,
    );
  }

  Future<pw.Document> buildDocument() async {
    final document = pw.Document(theme: await _buildTheme());
    document.addPage(
      pw.MultiPage(
        pageFormat: _receiptFormat,
        margin: const pw.EdgeInsets.all(4 * PdfPageFormat.mm),
        build: (_) => <pw.Widget>[
          pw.Center(
            child: pw.Text(
              settings.name,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(
              'Recibo de compra',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
          if (settings.address.trim().isNotEmpty) ...[
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text(settings.address, style: _small),
            ),
          ],
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(
              '${settings.countryCode} ${settings.phone}',
              style: _small,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Divider(),
          _row('Pedido', order.code),
          _row('Fecha', formatDateTime(order.createdAt)),
          _row('Tipo', order.type.label),
          if (order.tableNumber != null)
            _row('Mesa', '${order.tableNumber}'),
          _row('Cliente', order.customerName),
          if (showCustomerPhone && order.customerPhone.trim().isNotEmpty)
            _row('Teléfono', order.customerPhone),
          if (order.deliveryAddress.trim().isNotEmpty)
            _row('Dirección', order.deliveryAddress),
          _row('Pago', order.paymentStatus.label),
          pw.Divider(),
          pw.Text('Productos', style: _section),
          pw.SizedBox(height: 3),
          ...order.items.map(
            (item) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _row('${item.quantity} x ${item.displayName}', formatCop(item.subtotal)),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 2, bottom: 3),
                  child: pw.Text(
                    '${formatCop(item.unitPrice)} c/u',
                    style: _small,
                  ),
                ),
              ],
            ),
          ),
          if (order.surcharges.isNotEmpty || order.deliveryFee > 0) ...[
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2, bottom: 4),
              child: pw.Container(height: 0.5, color: PdfColors.grey300),
            ),
            ...order.surcharges.map((c) => _row(
                  c.note.trim().isNotEmpty ? c.note.trim() : 'Cargo adicional',
                  formatCop(c.amount),
                )),
            if (order.deliveryFee > 0)
              _row('Domicilio', formatCop(order.deliveryFee)),
          ],
          pw.Divider(),
          _row('Subtotal', formatCop(order.subtotal + order.surchargesTotal + order.deliveryFee)),
          if (order.tip > 0) _row('Propina (no incluida en ventas)', formatCop(order.tip)),
          _row(
            'TOTAL A PAGAR',
            formatCop(order.chargedTotal),
            strong: true,
            fontSize: 11,
          ),
          if (order.payments.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text('Detalle del pago', style: _section),
            pw.SizedBox(height: 3),
            ...order.payments.map(
              (payment) => _row(
                settings.paymentLabel(payment.method.name),
                formatCop(payment.amount),
              ),
            ),
            if (order.paidByNameOrFallback.isNotEmpty)
              _row('Cobrado por', order.paidByNameOrFallback),
          ],
          if (order.notes.trim().isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text('Notas', style: _section),
            pw.SizedBox(height: 3),
            pw.Text(order.notes, style: _small),
          ],
          pw.SizedBox(height: 10),
          pw.Divider(),
          pw.Center(
            child: pw.Text(
              '¡Gracias por su compra!',
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Center(child: pw.Text(settings.name, style: _small)),
        ],
      ),
    );
    return document;
  }

  Future<Uint8List> buildBytes() async => (await buildDocument()).save();

  Future<void> printReceipt() async {
    final bytes = await buildBytes();
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'Recibo ${order.code}',
      format: _receiptFormat,
      dynamicLayout: false,
    );
  }

  Future<void> shareReceipt() async {
    final bytes = await buildBytes();
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Recibo ${order.code}.pdf',
    );
  }

  static pw.Widget _row(
    String label,
    String value, {
    bool strong = false,
    double fontSize = 9,
  }) {
    final style = pw.TextStyle(
      fontSize: fontSize,
      fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 3,
            child: pw.Text(label, style: style),
          ),
          pw.SizedBox(width: 6),
          pw.Expanded(
            flex: 2,
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

class GroupedReceiptPrintService {
  const GroupedReceiptPrintService({
    required this.orders,
    required this.settings,
  });

  final List<Order> orders;
  final RestaurantSettings settings;

  static pw.TextStyle get _small =>
      const pw.TextStyle(fontSize: 8, color: PdfColors.grey700);
  static pw.TextStyle get _section =>
      pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);

  static const PdfPageFormat _receiptFormat = PdfPageFormat(
    80 * PdfPageFormat.mm,
    297 * PdfPageFormat.mm,
    marginAll: 4 * PdfPageFormat.mm,
  );

  static Future<pw.ThemeData> _buildTheme() async {
    final fontData = await rootBundle.load('assets/fonts/Geist-Regular.ttf');
    final font = pw.Font.ttf(fontData);
    return pw.ThemeData.withFont(
      base: font,
      bold: font,
      italic: font,
      boldItalic: font,
    );
  }

  Future<pw.Document> buildDocument() async {
    final sorted = [...orders]
      ..sort((a, b) => a.paidAtOrFallback.compareTo(b.paidAtOrFallback));
    final baseTotal = sorted.fold<double>(0, (s, o) => s + o.total);
    final subtotal = sorted.fold<double>(0, (s, o) => s + o.subtotal);
    final tax = sorted.fold<double>(0, (s, o) => s + o.tax);
    final surchargesTotal =
        sorted.fold<double>(0, (s, o) => s + o.surchargesTotal);
    final deliveryTotal = sorted.fold<double>(0, (s, o) => s + o.deliveryFee);
    final tipTotal = sorted.fold<double>(0, (s, o) => s + o.tip);
    final total = sorted.fold<double>(0, (s, o) => s + o.chargedTotal);
    final table = sorted.first.tableNumber;
    final customer = sorted
        .map((o) => o.customerName.trim())
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');
    final paidBy = sorted
        .map((o) => o.paidByNameOrFallback.trim())
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');
    final paidAt = sorted.last.paidAtOrFallback;
    final paymentSummary = <String, double>{};
    for (final order in sorted) {
      final payments = order.payments.isNotEmpty
          ? order.payments
          : [OrderPayment(method: order.paymentMethod, amount: order.chargedTotal)];
      for (final p in payments) {
        final label = settings.paymentLabel(p.method.name);
        paymentSummary[label] = (paymentSummary[label] ?? 0) + p.amount;
      }
    }

    final document = pw.Document(theme: await _buildTheme());
    document.addPage(
      pw.MultiPage(
        pageFormat: _receiptFormat,
        margin: const pw.EdgeInsets.all(4 * PdfPageFormat.mm),
        build: (_) => <pw.Widget>[
          pw.Center(
            child: pw.Text(
              settings.name,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(
              'Recibo de pago agrupado',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
          if (settings.address.trim().isNotEmpty) ...[
            pw.SizedBox(height: 3),
            pw.Center(child: pw.Text(settings.address, style: _small)),
          ],
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(
              '${settings.countryCode} ${settings.phone}',
              style: _small,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Divider(),
          if (table != null) _row('Mesa', '$table'),
          _row('Fecha de pago', formatDateTime(paidAt)),
          _row('Pedidos', '${sorted.length}'),
          if (customer.isNotEmpty) _row('Cliente', customer),
          if (paidBy.isNotEmpty) _row('Cobrado por', paidBy),
          pw.Divider(),
          ...sorted.expand((order) {
            final idx = sorted.indexOf(order) + 1;
            return <pw.Widget>[
              pw.Text(
                'Pedido $idx/${sorted.length} · ${order.code}',
                style: _section,
              ),
              pw.SizedBox(height: 2),
              ...order.items.map(
                (item) => pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _row(
                      '${item.quantity} x ${item.displayName}',
                      formatCop(item.subtotal),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(left: 2, bottom: 2),
                      child: pw.Text(
                        '${formatCop(item.unitPrice)} c/u',
                        style: _small,
                      ),
                    ),
                  ],
                ),
              ),
              if (order.surcharges.isNotEmpty || order.deliveryFee > 0) ...[
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 2, bottom: 4),
                  child: pw.Container(height: 0.5, color: PdfColors.grey300),
                ),
                ...order.surcharges.map((c) => _row(
                      c.note.trim().isNotEmpty ? c.note.trim() : 'Cargo adicional',
                      formatCop(c.amount),
                    )),
                if (order.deliveryFee > 0)
                  _row('Domicilio', formatCop(order.deliveryFee)),
              ],
              if (order.tip > 0) _row('Propina', formatCop(order.tip)),
              _row('Total pedido', formatCop(order.chargedTotal), strong: true),
              pw.SizedBox(height: 4),
            ];
          }),
          pw.Divider(),
          _row('Subtotal', formatCop(subtotal + surchargesTotal + deliveryTotal)),
          if (deliveryTotal > 0)
            _row('Domicilio (no incluido en ventas)', formatCop(deliveryTotal)),
          if (tipTotal > 0)
            _row('Propina (no incluida en ventas)', formatCop(tipTotal)),
          _row('TOTAL PAGADO', formatCop(total), strong: true, fontSize: 11),
          if (paymentSummary.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text('Detalle del pago', style: _section),
            pw.SizedBox(height: 3),
            ...paymentSummary.entries.map(
              (e) => _row(e.key, formatCop(e.value)),
            ),
          ],
          pw.SizedBox(height: 10),
          pw.Divider(),
          pw.Center(
            child: pw.Text(
              '¡Gracias por su compra!',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Center(child: pw.Text(settings.name, style: _small)),
        ],
      ),
    );
    return document;
  }

  Future<Uint8List> buildBytes() async => (await buildDocument()).save();

  Future<void> printReceipt() async {
    final bytes = await buildBytes();
    final table = orders.first.tableNumber;
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: table != null ? 'Recibo Mesa $table' : 'Recibo agrupado',
      format: _receiptFormat,
      dynamicLayout: false,
    );
  }

  Future<void> shareReceipt() async {
    final bytes = await buildBytes();
    final table = orders.isNotEmpty ? orders.first.tableNumber : null;
    await Printing.sharePdf(
      bytes: bytes,
      filename: table != null ? 'Recibo Mesa $table.pdf' : 'Recibo agrupado.pdf',
    );
  }

  static pw.Widget _row(
    String label,
    String value, {
    bool strong = false,
    double fontSize = 9,
  }) {
    final style = pw.TextStyle(
      fontSize: fontSize,
      fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(flex: 3, child: pw.Text(label, style: style)),
          pw.SizedBox(width: 6),
          pw.Expanded(
            flex: 2,
            child: pw.Text(value, textAlign: pw.TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }
}
