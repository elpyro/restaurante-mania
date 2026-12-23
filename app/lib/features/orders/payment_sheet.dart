import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/order.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

class PaymentResult {
  const PaymentResult({
    required this.payments,
    required this.surcharges,
    required this.deliveryFee,
    required this.tip,
    required this.totalCharged,
  });

  final List<OrderPayment> payments;
  final List<OrderCharge> surcharges;
  final double deliveryFee;
  final double tip;
  final double totalCharged;
}

class _ChargeEntry {
  _ChargeEntry({this.amount = 0, this.note = ''});
  double amount;
  String note;
}

Future<PaymentResult?> showPaymentSheet(
  BuildContext context, {
  required double total,
  required String title,
  String subtitle = '',
}) {
  final repo = context.read<RestaurantRepository>();
  final settings = repo.settings;
  final enabled = PaymentMethod.values
      .where((method) => settings.paymentMethods.contains(method.name))
      .toList();
  if (enabled.isEmpty) enabled.add(PaymentMethod.cash);
  final labels = <PaymentMethod, String>{
    for (final method in enabled) method: settings.paymentLabel(method.name),
  };
  return Navigator.of(context).push<PaymentResult>(
    MaterialPageRoute(
      builder: (_) => PaymentSheetScreen(
        baseTotal: total,
        title: title,
        subtitle: subtitle,
        methods: enabled,
        labels: labels,
        initialTipPercent: repo.lastTipPercent,
        onTipPercentChanged: (value) => repo.setLastTipPercent(value),
        initialDeliveryFee: repo.lastDeliveryFee,
        onDeliveryFeeChanged: (value) => repo.setLastDeliveryFee(value),
      ),
    ),
  );
}

class _PaymentEntry {
  _PaymentEntry({required this.method, required this.amount});
  PaymentMethod method;
  double amount;
  String note = '';
}

class PaymentSheetScreen extends StatefulWidget {
  const PaymentSheetScreen({
    super.key,
    required this.baseTotal,
    required this.title,
    required this.subtitle,
    required this.methods,
    required this.labels,
    required this.initialTipPercent,
    required this.onTipPercentChanged,
    required this.initialDeliveryFee,
    required this.onDeliveryFeeChanged,
  });

  final double baseTotal;
  final String title;
  final String subtitle;
  final List<PaymentMethod> methods;
  final Map<PaymentMethod, String> labels;
  final double initialTipPercent;
  final ValueChanged<double> onTipPercentChanged;
  final double initialDeliveryFee;
  final ValueChanged<double> onDeliveryFeeChanged;

  @override
  State<PaymentSheetScreen> createState() => _PaymentSheetScreenState();
}

class _PaymentSheetScreenState extends State<PaymentSheetScreen> {
  late final List<_PaymentEntry> _entries;
  final List<_ChargeEntry> _charges = [];
  late double _tipPercent;
  double _tipFixedAmount = 0;
  bool _tipIsFixed = false;
  late double _deliveryFee;
  String? _error;
  final TextEditingController _tipFixedCtrl = TextEditingController();

  static const _tipPresets = <double>[0, 5, 10];

  @override
  void initState() {
    super.initState();
    _tipPercent = widget.initialTipPercent;
    _deliveryFee = widget.initialDeliveryFee;
    _entries = [
      _PaymentEntry(method: widget.methods.first, amount: _totalToCharge),
    ];
  }

  @override
  void dispose() {
    _tipFixedCtrl.dispose();
    super.dispose();
  }

  double get _surchargesTotal =>
      _charges.fold(0, (s, c) => s + (c.amount < 0 ? 0 : c.amount));
  double get _tipAmount => _tipIsFixed
      ? (_tipFixedAmount < 0 ? 0 : _tipFixedAmount)
      : (widget.baseTotal * _tipPercent / 100);
  double get _totalToCharge =>
      widget.baseTotal + _surchargesTotal + _deliveryFee + _tipAmount;
  double get _sum => _entries.fold(0, (s, e) => s + e.amount);

  void _syncSinglePayment() {
    if (_entries.length == 1) {
      _entries.first.amount = _totalToCharge;
    }
  }

  void _setTipPercent(double percent) {
    setState(() {
      _tipIsFixed = false;
      _tipFixedAmount = 0;
      _tipFixedCtrl.clear();
      _tipPercent = percent.clamp(0, 100);
      _error = null;
      _syncSinglePayment();
    });
    widget.onTipPercentChanged(_tipPercent);
  }

  void _setTipFixedAmount(double amount) {
    setState(() {
      _tipIsFixed = true;
      _tipFixedAmount = amount < 0 ? 0 : amount;
      _error = null;
      _syncSinglePayment();
    });
    // Intencional: el valor directo "Otro" no se recuerda para el próximo cobro.
  }

  void _setDeliveryFee(double value) {
    setState(() {
      _deliveryFee = value < 0 ? 0 : value;
      _error = null;
      _syncSinglePayment();
    });
    widget.onDeliveryFeeChanged(_deliveryFee);
  }

  void _addCharge() {
    setState(() {
      _charges.add(_ChargeEntry());
      _error = null;
      _syncSinglePayment();
    });
  }

  void _removeCharge(int index) {
    setState(() {
      _charges.removeAt(index);
      _error = null;
      _syncSinglePayment();
    });
  }

  void _addEntry() {
    setState(() {
      final remaining = _totalToCharge - _sum;
      _entries.add(_PaymentEntry(
        method: widget.methods.first,
        amount: remaining > 0 ? remaining : 0,
      ));
      _error = null;
    });
  }

  void _removeEntry(int index) {
    if (_entries.length <= 1) return;
    setState(() {
      _entries.removeAt(index);
      if (_entries.length == 1) _entries.first.amount = _totalToCharge;
      _error = null;
    });
  }

  void _confirm() {
    final totalToCharge = _totalToCharge;
    final sum = _sum;
    if ((sum - totalToCharge).abs() > 1) {
      setState(() => _error =
          'La suma de pagos (${formatCop(sum)}) debe ser igual al total (${formatCop(totalToCharge)}).');
      return;
    }
    for (final e in _entries) {
      if (e.amount <= 0) {
        setState(() => _error = 'Cada método debe tener un monto mayor a 0.');
        return;
      }
    }
    for (final c in _charges) {
      if (c.amount < 0) {
        setState(() => _error = 'El cargo no puede ser negativo.');
        return;
      }
      if (c.amount == 0 && c.note.trim().isNotEmpty) {
        setState(() => _error = 'Ingresa el monto del cargo "${c.note.trim()}".');
        return;
      }
    }
    if (_entries.length > 1) {
      final others = _entries
          .sublist(0, _entries.length - 1)
          .fold<double>(0, (s, e) => s + e.amount);
      _entries.last.amount = totalToCharge - others;
    } else {
      _entries.first.amount = totalToCharge;
    }
    final surcharges = _charges
        .where((c) => c.amount > 0)
        .map((c) => OrderCharge(amount: c.amount, note: c.note.trim()))
        .toList();
    Navigator.of(context).pop(
      PaymentResult(
        payments: _entries
            .map((e) => OrderPayment(
                  method: e.method,
                  amount: e.amount,
                  note: e.note.trim(),
                ))
            .toList(),
        surcharges: surcharges,
        deliveryFee: _deliveryFee,
        tip: _tipAmount,
        totalCharged: totalToCharge,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final multi = _entries.length > 1;
    final tipAmount = _tipAmount;
    final totalToCharge = _totalToCharge;
    return Scaffold(
      backgroundColor: AppTheme.canvas,
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: AppTheme.canvas,
        surfaceTintColor: Colors.transparent,
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _confirm,
              icon: const Icon(Icons.payments_outlined, size: 18),
              label: Text('Confirmar pago · ${formatCop(totalToCharge)}'),
              style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brand,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16)),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (widget.subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(widget.subtitle,
                  style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF78716C),
                      fontWeight: FontWeight.w600)),
            ),
          _sectionCard(
            child: Column(
              children: [
                _summaryRow('Total de productos', widget.baseTotal),
                if (_charges.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _summaryRow('Cargos adicionales', _surchargesTotal),
                ],
                if (_deliveryFee > 0) ...[
                  const SizedBox(height: 8),
                  _summaryRow('Domicilio', _deliveryFee),
                ],
                if (tipAmount > 0) ...[
                  const SizedBox(height: 8),
                  _summaryRow(
                      _tipIsFixed
                          ? 'Propina (valor directo)'
                          : 'Propina (${_tipPercent.toStringAsFixed(_tipPercent % 1 == 0 ? 0 : 1)}%)',
                      tipAmount),
                ],
                const Divider(height: 20),
                Row(children: [
                  const Text('Total a cobrar',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text(formatCop(totalToCharge),
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.brandDark)),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 18),

          Row(
            children: [
              const Expanded(
                child: Text('Cargos adicionales',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.ink)),
              ),
              TextButton.icon(
                onPressed: _addCharge,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Agregar cargo'),
              ),
            ],
          ),
          if (_charges.isEmpty)
            _sectionCard(
              child: const Text('Sin cargos adicionales.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF78716C))),
            ),
          ..._charges.asMap().entries.map((entry) {
            final i = entry.key;
            final c = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _sectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text('Cargo ${i + 1}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                        onPressed: () => _removeCharge(i),
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 18, color: AppTheme.danger),
                        visualDensity: VisualDensity.compact,
                      ),
                    ]),
                    TextFormField(
                      initialValue: c.amount == 0 ? '' : _amountText(c.amount),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Monto', prefixText: '\$ '),
                      onChanged: (v) => setState(() {
                        c.amount = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                        _error = null;
                        _syncSinglePayment();
                      }),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      initialValue: c.note,
                      decoration: const InputDecoration(
                          labelText: 'Nota (opcional)',
                          hintText: 'Ej. domicilio extra'),
                      onChanged: (v) => c.note = v,
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 18),
          const Text('Domicilio',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.ink)),
          const SizedBox(height: 8),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue:
                      _deliveryFee == 0 ? '' : _amountText(_deliveryFee),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Valor domicilio',
                    prefixText: '\$ ',
                    hintText: '0',
                  ),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                    _setDeliveryFee(parsed);
                  },
                ),
                const SizedBox(height: 8),
                const Text(
                    'El domicilio se recuerda para el próximo cobro y no se incluye en ventas.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF78716C))),
              ],
            ),
          ),

          const SizedBox(height: 18),
          const Text('Propina',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.ink)),
          const SizedBox(height: 8),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ..._tipPresets.map((p) => ChoiceChip(
                          label: Text('${p.toStringAsFixed(0)}%'),
                          selected: !_tipIsFixed && _tipPercent == p,
                          showCheckmark: false,
                          onSelected: (_) => _setTipPercent(p),
                        )),
                    ChoiceChip(
                      label: const Text('Otro'),
                      selected: _tipIsFixed,
                      showCheckmark: false,
                      onSelected: (_) {
                        if (_tipIsFixed) return;
                        setState(() {
                          _tipIsFixed = true;
                          _tipFixedAmount = 0;
                          _tipFixedCtrl.clear();
                          _error = null;
                          _syncSinglePayment();
                        });
                      },
                    ),
                  ],
                ),
                if (_tipIsFixed) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _tipFixedCtrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Valor de propina',
                      prefixText: '\$ ',
                      hintText: '0',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final parsed =
                          double.tryParse(v.replaceAll(',', '.')) ?? 0;
                      _setTipFixedAmount(parsed);
                    },
                  ),
                ],
                if (tipAmount > 0) ...[
                  const SizedBox(height: 10),
                  Text(
                      _tipIsFixed
                          ? 'Propina: ${formatCop(tipAmount)}'
                          : 'Propina calculada: ${formatCop(tipAmount)}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.brandDark)),
                ],
                const SizedBox(height: 8),
                Text(
                    _tipIsFixed
                        ? 'La propina es un valor directo, no se recuerda para el próximo cobro y no se incluye en ventas.'
                        : 'La propina porcentual se recuerda para el próximo cobro y no se incluye en ventas.',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF78716C))),
              ],
            ),
          ),

          const SizedBox(height: 18),
          const Text('Método(s) de pago',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.ink)),
          const SizedBox(height: 8),
          ..._entries.asMap().entries.map((entry) {
            final i = entry.key;
            final e = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _sectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text('Pago ${i + 1}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    if (_entries.length > 1)
                      IconButton(
                          onPressed: () => _removeEntry(i),
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 18, color: AppTheme.danger),
                          visualDensity: VisualDensity.compact),
                  ]),
                  Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: widget.methods.map((m) {
                        return ChoiceChip(
                          label: Text(widget.labels[m] ?? m.label),
                          selected: e.method == m,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => e.method = m),
                        );
                      }).toList()),
                  if (multi) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: _amountText(e.amount),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'Monto', prefixText: '\$ '),
                      onChanged: (v) => setState(() {
                        e.amount = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                        _error = null;
                      }),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      initialValue: e.note,
                      decoration: const InputDecoration(
                          labelText: 'Nota (opcional)',
                          hintText: 'Referencia, comprobante...'),
                      onChanged: (v) => e.note = v,
                    ),
                  ],
                ]),
              ),
            );
          }),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: _addEntry,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Agregar método de pago')),
          ),
          if (multi) ...[
            const SizedBox(height: 4),
            Row(children: [
              Text('Suma: ${formatCop(_sum)}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: (_sum - totalToCharge).abs() > 1
                          ? AppTheme.danger
                          : AppTheme.success)),
              const Spacer(),
              Text(
                  'Falta: ${formatCop((totalToCharge - _sum).clamp(0, double.infinity))}',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF78716C))),
            ]),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!,
                style: const TextStyle(
                    fontSize: 12, color: AppTheme.danger, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }

  static String _amountText(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  static Widget _summaryRow(String label, double value) {
    return Row(
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF57534E))),
        const Spacer(),
        Text(formatCop(value),
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.ink)),
      ],
    );
  }

  static Widget _sectionCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: child,
    );
  }
}
