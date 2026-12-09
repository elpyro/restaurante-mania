import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/order.dart';
import '../../core/services/receipt_print_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../orders/order_detail_screen.dart';

class SalesDetailScreen extends StatelessWidget {
  const SalesDetailScreen({super.key, required this.orders});

  final List<Order> orders;

  List<List<Order>> _groupOrders(List<Order> sorted) {
    final groups = <List<Order>>[];
    final used = <String>{};

    for (var i = 0; i < sorted.length; i++) {
      final order = sorted[i];
      if (used.contains(order.id)) continue;
      final group = <Order>[order];
      used.add(order.id);

      for (var j = i + 1; j < sorted.length; j++) {
        final other = sorted[j];
        if (used.contains(other.id)) continue;
        if (_samePaymentGroup(order, other)) {
          group.add(other);
          used.add(other.id);
        }
      }
      group.sort((a, b) => a.paidAtOrFallback.compareTo(b.paidAtOrFallback));
      groups.add(group);
    }

    groups.sort(
      (a, b) => b.last.paidAtOrFallback.compareTo(a.last.paidAtOrFallback),
    );
    return groups;
  }

  bool _samePaymentGroup(Order a, Order b) {
    final aGroup = a.paymentGroupId?.trim();
    final bGroup = b.paymentGroupId?.trim();
    if (aGroup != null &&
        aGroup.isNotEmpty &&
        bGroup != null &&
        bGroup.isNotEmpty) {
      return aGroup == bGroup;
    }

    // Heurística para cobros históricos sin paymentGroupId.
    if (a.tableNumber == null || a.tableNumber != b.tableNumber) return false;
    if (a.paidByNameOrFallback != b.paidByNameOrFallback) return false;
    final diff = a.paidAtOrFallback.difference(b.paidAtOrFallback).abs();
    return diff <= const Duration(minutes: 2);
  }

  @override
  Widget build(BuildContext context) {
    final total = orders.fold<double>(0, (sum, order) => sum + order.salesTotal);
    final deliveryTotal =
        orders.fold<double>(0, (sum, order) => sum + order.deliveryFee);
    final tipTotal = orders.fold<double>(0, (sum, order) => sum + order.tip);
    final sorted = [...orders]
      ..sort((a, b) => b.paidAtOrFallback.compareTo(a.paidAtOrFallback));
    final groups = _groupOrders(sorted);

    return Scaffold(
      appBar: AppBar(title: const Text('Detalle de ventas cobradas')),
      body: RefreshIndicator(
        onRefresh: context.read<RestaurantRepository>().refreshOperational,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: HelpHint(
                'Esta pantalla lista las ventas cobradas de un día o rango. '
                'Úsala para revisar cada pedido, su cliente y su forma de pago. '
                'Tip: los cobros agrupados de la misma mesa se muestran juntos.',
              ),
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFEDEAE6)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.payments_outlined,
                      size: 20,
                      color: AppTheme.success,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Ventas (sin propina)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF78716C),
                          ),
                        ),
                        Text(
                          formatCop(total),
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.ink,
                          ),
                        ),
                        if (deliveryTotal > 0 || tipTotal > 0)
                          Text(
                            'Domicilios: ${formatCop(deliveryTotal)} · Propinas: ${formatCop(tipTotal)} · Cobrado: ${formatCop(total + deliveryTotal + tipTotal)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF78716C),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '${sorted.length} op.',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF78716C),
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader(title: 'Operaciones realizadas'),
            if (groups.isEmpty)
              const EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Sin operaciones cobradas',
                message: 'Los cobros aparecerán aquí cuando se paguen pedidos.',
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 900;
                  final tiles = groups
                      .map(
                        (group) => group.length > 1
                            ? GroupedSaleTile(orders: group)
                            : SaleTile(order: group.first),
                      )
                      .toList();
                  if (!wide) {
                    return Column(
                      children: [
                        for (final tile in tiles)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: tile,
                          ),
                      ],
                    );
                  }
                  final tileWidth = ((constraints.maxWidth - 10) / 2)
                      .clamp(320.0, 560.0);
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final tile in tiles)
                        SizedBox(width: tileWidth, child: tile),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class GroupedSaleTile extends StatelessWidget {
  const GroupedSaleTile({super.key, required this.orders});

  final List<Order> orders;

  @override
  Widget build(BuildContext context) {
    final settings = context.read<RestaurantRepository>().settings;
    final sorted = [...orders]
      ..sort((a, b) => a.paidAtOrFallback.compareTo(b.paidAtOrFallback));
    final total = sorted.fold<double>(0, (s, o) => s + o.chargedTotal);
    final table = sorted.first.tableNumber;
    final customer = sorted
        .map((o) => o.customerName.trim())
        .firstWhere((n) => n.isNotEmpty, orElse: () => 'Mesa ${table ?? '-'}');
    final paidBy = sorted.first.paidByNameOrFallback;
    final paymentLabel = settings.paymentLabel(sorted.first.paymentMethod.name);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD6F0DE)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          leading: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppTheme.success.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.receipt_long_outlined,
              size: 18,
              color: AppTheme.success,
            ),
          ),
          title: Text(
            table != null ? 'Mesa $table · ${sorted.length} pedidos' : '${sorted.length} pedidos agrupados',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 2),
              Text(
                formatDateTime(sorted.last.paidAtOrFallback),
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF78716C)),
              ),
              Text(
                'Cobrado por: $paidBy · $paymentLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.brandDark,
                ),
              ),
              Text(
                '$customer · Total ${formatCop(total)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF78716C)),
              ),
            ],
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatCop(total),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const Text(
                'Agrupado',
                style: TextStyle(fontSize: 10, color: AppTheme.success),
              ),
            ],
          ),
          children: [
            ...sorted.map(
              (order) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _GroupedOrderRow(order: order),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  try {
                    await GroupedReceiptPrintService(
                      orders: sorted,
                      settings: settings,
                    ).printReceipt();
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('No se pudo imprimir el ticket: $error'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Imprimir ticket agrupado'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupedOrderRow extends StatelessWidget {
  const _GroupedOrderRow({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFAFAF9),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OrderDetailScreen(orderId: order.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.code,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    Text(
                      '${order.itemCount} producto(s) · ${formatDateTime(order.paidAtOrFallback)}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF78716C),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                formatCop(order.chargedTotal),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFFA8A29E)),
            ],
          ),
        ),
      ),
    );
  }
}

class SaleTile extends StatelessWidget {
  const SaleTile({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final settings = context.read<RestaurantRepository>().settings;
    final customer = order.customerName.trim().isEmpty
        ? 'Mesa ${order.tableNumber ?? '-'}'
        : order.customerName.trim();
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OrderDetailScreen(orderId: order.id),
          ),
        ),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEDEAE6)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: AppTheme.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 18,
                  color: AppTheme.success,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.code,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatDateTime(order.paidAtOrFallback),
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF78716C),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Cobrado por: ${order.paidByNameOrFallback} · '
                      '${settings.paymentLabel(order.paymentMethod.name)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.brandDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$customer · ${order.itemCount} producto(s)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF78716C),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCop(order.chargedTotal),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    order.status.label,
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppTheme.success,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
