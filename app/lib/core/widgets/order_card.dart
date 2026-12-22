import 'package:flutter/material.dart';

import '../models/order.dart';
import '../theme/app_theme.dart';
import '../theme/status_colors.dart';
import '../utils/formatters.dart';
import 'common.dart';

class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.order,
    this.onTap,
    this.actions = const [],
    this.sequenceLabel,
  });

  final Order order;
  final VoidCallback? onTap;
  final List<Widget> actions;
  final String? sequenceLabel;

  IconData get _typeIcon => switch (order.type) {
        OrderType.pickup => Icons.shopping_bag_outlined,
        OrderType.delivery => Icons.delivery_dining_outlined,
        OrderType.table => Icons.table_restaurant_outlined,
      };

  static const _itemsTextStyle = TextStyle(
    fontSize: 12,
    color: Color(0xFF57534E),
  );

  static const _moreItemsTextStyle = TextStyle(
    fontWeight: FontWeight.w800,
    color: AppTheme.brandDark,
  );

  /// Resumen de ítems con hasta [visibleCount] productos visibles y
  /// «+N más» en negrita para los restantes.
  ///
  /// [lastLabelOverride] permite acortar el nombre del último ítem visible
  /// (por ejemplo con «…») para aprovechar las 3 líneas cuando el siguiente
  /// plato tiene un nombre muy largo.
  TextSpan _itemsSpan(
    List<String> labels,
    int visibleCount, {
    String? lastLabelOverride,
  }) {
    final shownLabels = labels.take(visibleCount).toList(growable: false);
    if (lastLabelOverride != null && shownLabels.isNotEmpty) {
      shownLabels[shownLabels.length - 1] = lastLabelOverride;
    }
    final shown = shownLabels.join(' · ');
    final remaining = labels.length - visibleCount;
    return TextSpan(
      style: _itemsTextStyle,
      children: [
        if (shown.isNotEmpty) TextSpan(text: shown),
        if (remaining > 0)
          TextSpan(
            text: '${shown.isEmpty ? '' : ' · '}+$remaining más',
            style: _moreItemsTextStyle,
          ),
      ],
    );
  }

  /// Indica si el resumen cabe completo en un máximo de 3 líneas.
  /// Usa exactamente el mismo estilo efectivo y configuración que `Text.rich`
  /// para que la medición coincida con el `RenderParagraph` real.
  bool _summaryFits(BuildContext context, TextSpan span, double maxWidth) {
    final defaultTextStyle = DefaultTextStyle.of(context);
    final effectiveSpan = TextSpan(
      style: defaultTextStyle.style,
      children: [span],
    );
    final painter = TextPainter(
      text: effectiveSpan,
      maxLines: 3,
      textAlign: defaultTextStyle.textAlign ?? TextAlign.start,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      textWidthBasis: defaultTextStyle.textWidthBasis,
      textHeightBehavior: defaultTextStyle.textHeightBehavior ??
          DefaultTextHeightBehavior.maybeOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: maxWidth);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final isWebOrder = order.source == 'web';
    final itemLabels = order.items
        .map((item) => '${item.quantity}× ${item.displayName}')
        .toList(growable: false);

    return Material(
      color: isWebOrder ? const Color(0xFFF0F9FF) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isWebOrder
                  ? const Color(0xFFBAE6FD)
                  : const Color(0xFFEDEAE6),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x081C1917),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(_typeIcon, size: 16, color: const Color(0xFF78716C)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            order.code,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                        if (sequenceLabel != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFFCD34D)),
                            ),
                            child: Text(
                              sequenceLabel!,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!order.synced) ...[
                    const Tooltip(
                      message: 'Pendiente de sincronizar',
                      child: Icon(
                        Icons.cloud_off_rounded,
                        size: 15,
                        color: AppTheme.warning,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (order.source == 'web') ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'Web',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  OrderStatusTimelineCompact(order: order),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                order.customerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${relativeTime(order.createdAt)} · ${order.type.label}'
                '${order.tableNumber != null ? ' ${order.tableNumber}' : ''}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFF78716C),
                ),
              ),
              if (order.deliveryAddress.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  order.deliveryAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF78716C),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final maxWidth = constraints.maxWidth;
                  final allSpan = _itemsSpan(itemLabels, itemLabels.length);
                  var visibleCount = itemLabels.length;
                  String? lastLabelOverride;
                  if (itemLabels.length > 1 &&
                      !_summaryFits(context, allSpan, maxWidth)) {
                    // Busca cuántos ítems completos caben en 3 líneas junto a
                    // «+N más». Si ni uno cabe, muestra al menos «+N más».
                    var low = 0;
                    var high = itemLabels.length - 1;
                    visibleCount = 0;
                    while (low <= high) {
                      final mid = (low + high) ~/ 2;
                      final span = _itemsSpan(itemLabels, mid);
                      if (_summaryFits(context, span, maxWidth)) {
                        visibleCount = mid;
                        low = mid + 1;
                      } else {
                        high = mid - 1;
                      }
                    }

                    // Si el siguiente plato tiene un nombre largo y no cabe
                    // completo, incluye al menos un prefijo suyo con «…»
                    // para aprovechar las líneas disponibles.
                    if (visibleCount < itemLabels.length - 1) {
                      final fullLabel = itemLabels[visibleCount];
                      var lo = 4;
                      var hi = fullLabel.length - 1;
                      String? found;
                      while (lo <= hi) {
                        final mid = (lo + hi) ~/ 2;
                        final truncated =
                            '${fullLabel.substring(0, mid).trimRight()}…';
                        final span = _itemsSpan(
                          itemLabels,
                          visibleCount + 1,
                          lastLabelOverride: truncated,
                        );
                        if (_summaryFits(context, span, maxWidth)) {
                          found = truncated;
                          lo = mid + 1;
                        } else {
                          hi = mid - 1;
                        }
                      }
                      if (found != null) {
                        visibleCount += 1;
                        lastLabelOverride = found;
                      }
                    }
                  }
                  return Text.rich(
                    _itemsSpan(
                      itemLabels,
                      visibleCount,
                      lastLabelOverride: lastLabelOverride,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  );
                },
              ),
              if (order.notes.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.sticky_note_2_outlined,
                        size: 14,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          order.notes.trim(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  if (order.paymentStatus != PaymentStatus.pending)
                    StatusPill(
                      label: order.paymentStatus.label,
                      color: paymentColor(order.paymentStatus),
                    )
                  else
                    const SizedBox.shrink(),
                  const Spacer(),
                  Text(
                    formatCop(order.total),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.brandDark,
                    ),
                  ),
                ],
              ),
              if (actions.isNotEmpty) ...[
                const Divider(height: 20),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Versión compacta del recorrido de estados para la lista: puntos y
/// conectores en vez de los textos completos del detalle, más la etiqueta del
/// estado actual para que se entienda de un vistazo.
class OrderStatusTimelineCompact extends StatelessWidget {
  const OrderStatusTimelineCompact({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final timeline = orderStatusTimeline(order.type);
    final current = timeline.indexOf(order.status);
    final cancelled = order.status == OrderStatus.cancelled;
    final doneColor = cancelled ? AppTheme.danger : AppTheme.success;

    return Tooltip(
      message: cancelled
          ? '${timeline.map((status) => status.label).join(' → ')} · Cancelado'
          : timeline.map((status) => status.label).join(' → '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < timeline.length; index++) ...[
            if (index > 0)
              Container(
                width: 5,
                height: 2,
                color: index <= current ? doneColor : const Color(0xFFE7E5E4),
              ),
            Container(
              width: 7,
              height: 5,
              decoration: BoxDecoration(
                color: index <= current ? doneColor : const Color(0xFFD6D3D1),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Text(
            order.status.label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: orderStatusColor(order.status),
            ),
          ),
        ],
      ),
    );
  }
}
