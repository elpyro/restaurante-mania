import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/order.dart';
import '../../core/services/receipt_print_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

class PaymentSuccessScreen extends StatefulWidget {
  const PaymentSuccessScreen({
    super.key,
    required this.orderIds,
    required this.baseTotal,
    this.surcharges = const [],
    required this.surchargesTotal,
    required this.deliveryFee,
    required this.tip,
    required this.totalCharged,
    required this.payments,
    this.groupTitle,
  });

  final List<String> orderIds;
  final double baseTotal;
  final List<OrderCharge> surcharges;
  final double surchargesTotal;
  final double deliveryFee;
  final double tip;
  final double totalCharged;
  final List<OrderPayment> payments;
  final String? groupTitle;

  @override
  State<PaymentSuccessScreen> createState() => _PaymentSuccessScreenState();
}

class _PaymentSuccessScreenState extends State<PaymentSuccessScreen> {
  bool _printing = false;
  bool _sharing = false;

  List<Order> _resolveOrders(RestaurantRepository repo) {
    final byId = {for (final o in repo.orders) o.id: o};
    return widget.orderIds.map((id) => byId[id]).whereType<Order>().toList();
  }

  Future<void> _print() async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final repo = context.read<RestaurantRepository>();
      final orders = _resolveOrders(repo);
      if (orders.isEmpty) {
        throw Exception('No se encontró el pedido para imprimir.');
      }
      if (orders.length == 1) {
        await ReceiptPrintService(
          order: orders.first,
          settings: repo.settings,
          showCustomerPhone: repo.canShowPhoneOnTicket(),
        ).printReceipt();
      } else {
        await GroupedReceiptPrintService(
          orders: orders,
          settings: repo.settings,
        ).printReceipt();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo imprimir el ticket: $error')),
      );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final repo = context.read<RestaurantRepository>();
      final orders = _resolveOrders(repo);
      if (orders.isEmpty) {
        throw Exception('No se encontró el pedido para compartir.');
      }
      if (orders.length == 1) {
        await ReceiptPrintService(
          order: orders.first,
          settings: repo.settings,
          showCustomerPhone: repo.canShowPhoneOnTicket(),
        ).shareReceipt();
      } else {
        await GroupedReceiptPrintService(
          orders: orders,
          settings: repo.settings,
        ).shareReceipt();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo compartir el ticket: $error')),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<RestaurantRepository>();
    final isGroup = widget.orderIds.length > 1;
    final title = widget.groupTitle ??
        (isGroup ? 'Cobro de mesa' : 'Pedido cobrado');

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      appBar: AppBar(
        backgroundColor: AppTheme.canvas,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text('Cobro registrado'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              const Icon(Icons.check_circle_rounded,
                  color: AppTheme.success, size: 72),
              const SizedBox(height: 12),
              const Text(
                'Cobro registrado',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF78716C),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFEDEAE6)),
                ),
                child: Column(
                  children: [
                    _row('Total productos', widget.baseTotal),
                    if (widget.surcharges.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Divider(height: 1, color: Color(0xFFF0EEEB)),
                      ),
                      ...widget.surcharges.map((c) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _row(
                              c.note.trim().isNotEmpty
                                  ? c.note.trim()
                                  : 'Cargo adicional',
                              c.amount,
                            ),
                          )),
                    ] else if (widget.surchargesTotal > 0) ...[
                      const SizedBox(height: 8),
                      _row('Cargos adicionales', widget.surchargesTotal),
                    ],
                    if (widget.deliveryFee > 0) ...[
                      const SizedBox(height: 8),
                      _row('Domicilio (no incluido en ventas)', widget.deliveryFee),
                    ],
                    if (widget.tip > 0) ...[
                      const SizedBox(height: 8),
                      _row('Propina (no incluida en ventas)', widget.tip),
                    ],
                    const Divider(height: 20),
                    _row('Total cobrado', widget.totalCharged, bold: true, accent: true),
                    if (widget.payments.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Pago',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF78716C))),
                      ),
                      const SizedBox(height: 6),
                      ...widget.payments.map((p) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: _row(
                              repo.settings.paymentLabel(p.method.name) +
                                  (p.note.trim().isNotEmpty
                                      ? ' (${p.note.trim()})'
                                      : ''),
                              p.amount,
                            ),
                          )),
                    ],
                  ],
                ),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _printing ? null : _print,
                icon: _printing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print_outlined),
                label: Text(_printing ? 'Imprimiendo...' : 'Imprimir ticket'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _sharing ? null : _share,
                icon: _sharing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.share_outlined),
                label: Text(_sharing ? 'Compartiendo...' : 'Compartir ticket'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brand,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Listo'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, double value, {bool bold = false, bool accent = false}) {
    final style = TextStyle(
      fontSize: bold ? 15 : 13,
      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
      color: accent ? AppTheme.brandDark : AppTheme.ink,
    );
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style: TextStyle(
                fontSize: bold ? 14 : 12.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: bold ? AppTheme.ink : const Color(0xFF57534E),
              )),
        ),
        Text(formatCop(value), style: style),
      ],
    );
  }
}
