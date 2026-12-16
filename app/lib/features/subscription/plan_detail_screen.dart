import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class PlanDetailScreen extends StatelessWidget {
  const PlanDetailScreen({
    super.key,
    required this.tier,
    required this.currentTier,
    required this.currency,
    required this.prices,
  });

  /// "basic" | "premium"
  final String tier;
  final String currentTier;
  final String currency;
  /// plans map: { monthly: {price, basicPrice, premiumPrice}, ... }
  final Map<String, dynamic> prices;

  bool get _isBasic => tier == 'basic';
  bool get _isCurrent => tier == currentTier;

  String _fmt(num n) {
    final s = n.toInt().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final pos = s.length - i;
      buf.write(s[i]);
      if (pos > 1 && pos % 3 == 1) buf.write('.');
    }
    return '$currency \$${buf.toString()}';
  }

  String _periodPrice(String period) {
    final p = prices[period];
    if (p is Map) {
      final byTier = _isBasic ? p['basicPrice'] : p['premiumPrice'];
      final raw = byTier is num ? byTier : p['price'];
      if (raw is num) return _fmt(raw);
    }
    return '$currency \$0';
  }

  @override
  Widget build(BuildContext context) {
    final title = _isBasic ? 'Plan Básico' : 'Plan Premium';
    final icon = _isBasic ? Icons.inventory_2_outlined : Icons.workspace_premium_outlined;
    final color = _isBasic ? const Color(0xFF0F766E) : AppTheme.brandDark;
    final subtitle = _isBasic
        ? 'Operación ágil para vender sin controlar inventario.'
        : 'Control total de operación e inventario.';

    final basicFeatures = <String>[
      'Página web del restaurante con menú digital',
      'Pedidos por QR en mesa y pedidos online',
      'Pedidos conectados a cocina en tiempo real',
      'POS, mesas y estados de pedido',
      'Caja, reportes y CRM de clientes',
      'Usuarios y roles de trabajo',
      'Nosotros te subimos tu menú',
      'Sin inventario operativo (no descuenta ni repone stock)',
    ];
    final premiumFeatures = <String>[
      'Todo lo del plan Básico',
      'Inventario con descuento/reposición automática de stock',
      'Recetas por producto e insumos',
      'Alertas de stock bajo y productos agotados',
      'Activación/desactivación automática de platos por disponibilidad',
      'Registro de pérdidas y seguimiento de insumos',
      'Acompañamiento prioritario',
    ];

    final features = _isBasic ? basicFeatures : premiumFeatures;

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFEDEAE6)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
                  child: Icon(icon, color: color, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.ink))),
                          if (_isCurrent) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(999)),
                              child: const Text('Plan actual', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF166534))),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(subtitle, style: const TextStyle(fontSize: 12.5, color: Color(0xFF78716C))),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Precios', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.ink)),
          ),
          const SizedBox(height: 8),
          _PriceRow(label: 'Mensual', value: _periodPrice('monthly'), note: '1 mes'),
          _PriceRow(label: 'Trimestral', value: _periodPrice('quarterly'), note: '3 meses'),
          _PriceRow(label: 'Anual', value: _periodPrice('annual'), note: '12 meses'),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Características', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.ink)),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEDEAE6)),
            ),
            child: Column(
              children: [
                for (var i = 0; i < features.length; i++) ...[
                  _FeatureRow(text: features[i], color: color),
                  if (i != features.length - 1)
                    const Divider(height: 14, color: Color(0xFFF3EFEB)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _isBasic
                ? 'Puedes pasar a Premium cuando quieras para activar inventario; tus datos se conservan.'
                : 'Incluye control de inventario para evitar ventas sin stock y medir pérdidas.',
            style: const TextStyle(fontSize: 12, color: Color(0xFF78716C)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({required this.label, required this.value, required this.note});
  final String label;
  final String value;
  final String note;
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFEDEAE6))),
      child: Row(
        children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.ink)),
            Text(note, style: const TextStyle(fontSize: 10.5, color: Color(0xFF78716C))),
          ])),
          Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.brandDark)),
        ],
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.text, required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Icons.check_circle_rounded, size: 16, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: Color(0xFF44403C), height: 1.35))),
      ],
    );
  }
}
