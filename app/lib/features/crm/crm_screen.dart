import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/repository.dart';
import '../../core/utils/phone_utils.dart';
import '../../core/models/customer.dart';
import '../../core/models/order.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../orders/new_order_screen.dart';

enum _CrmSort { recent, name, spent, orders }

class CrmScreen extends StatefulWidget {
  const CrmScreen({super.key});

  @override
  State<CrmScreen> createState() => _CrmScreenState();
}

class _CrmScreenState extends State<CrmScreen> {
  final _search = TextEditingController();
  String _query = '';
  _CrmSort _sort = _CrmSort.recent;
  bool _showVisits = false;
  bool _exporting = false;

  static const int _pageSize = 15;
  bool _loadingCustomers = true;
  bool _loadingCounts = true;
  String? _customersError;
  List<CustomerRecord> _allCustomers = const [];
  int _page = 0;
  int _totalCustomers = 0;

  int _todayTotalVisits = 0;
  int _todayRegisteredVisits = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCustomers();
      _loadVisitCounts();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _tenantId => context.read<RestaurantRepository>().tenantId;

  CollectionReference<Map<String, dynamic>> get _customersRef =>
      FirebaseFirestore.instance
          .collection('tenants')
          .doc(_tenantId)
          .collection('customers');

  CollectionReference<Map<String, dynamic>> get _visitsRef =>
      FirebaseFirestore.instance
          .collection('tenants')
          .doc(_tenantId)
          .collection('webVisits');

  String _bogotaDayKey(DateTime now) {
    final bogota = now.toUtc().subtract(const Duration(hours: 5));
    final y = bogota.year.toString().padLeft(4, '0');
    final m = bogota.month.toString().padLeft(2, '0');
    final d = bogota.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _loadCustomers() async {
    setState(() {
      _loadingCustomers = true;
      _customersError = null;
    });
    try {
      // SDK nativo Firestore (cache offline nativa). Se carga la colección y se
      // pagina en UI (15 por página). Para restaurantes el volumen es pequeño y
      // el SDK evita relecturas con cache.
      final snap = await _customersRef
          .orderBy('lastOrderAt', descending: true)
          .get(const GetOptions(source: Source.serverAndCache));
      final customers = snap.docs
          .map((d) {
            final data = Map<String, dynamic>.from(d.data());
            data['id'] = (data['id'] as String?)?.trim().isNotEmpty == true
                ? data['id']
                : d.id;
            return CustomerRecord.fromJson(data);
          })
          .where((c) => c.hasPhone)
          .toList();
      int total = customers.length;
      try {
        final agg = await _customersRef
            .where('normalizedPhone', isGreaterThan: '')
            .count()
            .get();
        total = agg.count ?? total;
      } catch (_) {
        // Si count() no está disponible, usamos el total cargado.
      }
      if (!mounted) return;
      // Fallback: si el SDK no devuelve clientes (cache vacía/permisos), usa
      // los clientes ya cargados en memoria por el repo.
      final resolved = customers.isNotEmpty
          ? customers
          : context.read<RestaurantRepository>().crmCustomers;
      setState(() {
        _allCustomers = resolved;
        _totalCustomers = customers.isNotEmpty ? total : resolved.length;
        _loadingCustomers = false;
        _page = 0;
      });
    } catch (e) {
      // Fallback a cache nativa si falla servidor.
      try {
        final snap = await _customersRef
            .orderBy('lastOrderAt', descending: true)
            .get(const GetOptions(source: Source.cache));
        final customers = snap.docs
            .map((d) {
              final data = Map<String, dynamic>.from(d.data());
              data['id'] = (data['id'] as String?)?.trim().isNotEmpty == true
                  ? data['id']
                  : d.id;
              return CustomerRecord.fromJson(data);
            })
            .where((c) => c.hasPhone)
            .toList();
        if (!mounted) return;
        final resolved = customers.isNotEmpty
            ? customers
            : context.read<RestaurantRepository>().crmCustomers;
        setState(() {
          _allCustomers = resolved;
          _totalCustomers = resolved.length;
          _loadingCustomers = false;
          _page = 0;
        });
      } catch (_) {
        if (!mounted) return;
        final fallback = context.read<RestaurantRepository>().crmCustomers;
        setState(() {
          _allCustomers = fallback;
          _totalCustomers = fallback.length;
          _loadingCustomers = false;
          _customersError = fallback.isEmpty
              ? 'No se pudieron cargar los clientes.'
              : null;
        });
      }
    }
  }

  Future<void> _loadVisitCounts() async {
    setState(() => _loadingCounts = true);
    try {
      final dayKey = _bogotaDayKey(DateTime.now());
      int? total;
      int? registered;
      try {
        final totalAgg =
            await _visitsRef.where('dayKey', isEqualTo: dayKey).count().get();
        total = totalAgg.count;
      } catch (_) {
        // fallback abajo
      }
      try {
        final regAgg = await _visitsRef
            .where('dayKey', isEqualTo: dayKey)
            .where('registered', isEqualTo: true)
            .count()
            .get();
        registered = regAgg.count;
      } catch (_) {
        // fallback abajo
      }

      if (total == null || registered == null) {
        // Fallback confiable: lee solo docs del día y calcula conteos.
        final snap =
            await _visitsRef.where('dayKey', isEqualTo: dayKey).get();
        total ??= snap.size;
        registered ??= snap.docs.where((d) => d.data()['registered'] == true).length;
      }

      if (!mounted) return;
      setState(() {
        _todayTotalVisits = total ?? 0;
        _todayRegisteredVisits = registered ?? 0;
        _loadingCounts = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingCounts = false);
    }
  }
  List<CustomerRecord> _filtered(List<CustomerRecord> customers) {
    final q = _query.trim().toLowerCase();
    final list = customers.where((c) {
      if (!c.hasPhone) return false;
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q) ||
          c.address.toLowerCase().contains(q) ||
          c.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();
    list.sort((a, b) {
      switch (_sort) {
        case _CrmSort.recent:
          return b.lastOrderAt.compareTo(a.lastOrderAt);
        case _CrmSort.name:
          final an = a.name.trim().isEmpty ? 'zzzz' : a.name.toLowerCase();
          final bn = b.name.trim().isEmpty ? 'zzzz' : b.name.toLowerCase();
          return an.compareTo(bn);
        case _CrmSort.spent:
          return b.totalSpent.compareTo(a.totalSpent);
        case _CrmSort.orders:
          return b.orderCount.compareTo(a.orderCount);
      }
    });
    return list;
  }

  List<CustomerRecord> get _pagedCustomers {
    final filtered = _filtered(_allCustomers);
    final start = (_page * _pageSize).clamp(0, filtered.length);
    final end = (start + _pageSize).clamp(0, filtered.length);
    return filtered.sublist(start, end);
  }

  int get _filteredCount => _filtered(_allCustomers).length;
  int get _totalPages =>
      _filteredCount == 0 ? 1 : ((_filteredCount - 1) ~/ _pageSize) + 1;

  void _goToPage(int page) {
    final maxPage = _totalPages - 1;
    setState(() => _page = page.clamp(0, maxPage));
  }

  Future<void> _exportExcel() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      // Exporta TODOS los clientes registrados (con teléfono), no solo la página.
      final customers = [..._allCustomers.where((c) => c.hasPhone)]
        ..sort((a, b) => b.lastOrderAt.compareTo(a.lastOrderAt));
      final excel = Excel.createExcel();
      final sheet = excel['Clientes'];
      excel.delete('Sheet1');
      sheet.appendRow([
        TextCellValue('Nombre'),
        TextCellValue('Teléfono'),
        TextCellValue('Dirección'),
        TextCellValue('Etiquetas'),
        TextCellValue('Pedidos'),
        TextCellValue('Total gastado'),
        TextCellValue('Último pedido'),
        TextCellValue('Último tipo'),
        TextCellValue('Notas'),
      ]);
      for (final c in customers) {
        sheet.appendRow([
          TextCellValue(c.name),
          TextCellValue(c.phone),
          TextCellValue(c.address),
          TextCellValue(c.tags.join(', ')),
          IntCellValue(c.orderCount),
          DoubleCellValue(c.totalSpent),
          TextCellValue(formatDateTime(c.lastOrderAt)),
          TextCellValue(c.lastType.label),
          TextCellValue(c.notes),
        ]);
      }
      final bytes = excel.save();
      if (bytes == null) throw Exception('No se pudo generar el archivo');
      final data = Uint8List.fromList(bytes);
      await Share.shareXFiles([
        XFile.fromData(
          data,
          name:
              'clientes_restaurante_mania_${DateTime.now().millisecondsSinceEpoch}.xlsx',
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      ], text: 'Clientes Restaurante Manía');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo exportar: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<RestaurantRepository>();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait<void>([
            _loadCustomers(),
            _loadVisitCounts(),
          ]);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: HelpHint(
                'Esta pantalla reúne clientes y visitas de la web. Úsala para '
                'contactar recurrentes, revisar etiquetas y medir el tráfico del '
                'catálogo. Tip: exporta la lista completa a Excel desde el botón superior.',
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _PanelChip(
                    label: 'Clientes',
                    icon: Icons.people_outline_rounded,
                    selected: !_showVisits,
                    onTap: () => setState(() => _showVisits = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PanelChip(
                    label: 'Visitas',
                    icon: Icons.visibility_outlined,
                    badge: _loadingCounts ? '…' : '$_todayTotalVisits',
                    selected: _showVisits,
                    onTap: () => setState(() => _showVisits = true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!_showVisits)
              ..._buildCustomersPanel(context, repo)
            else
              ..._buildVisitsPanel(),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildCustomersPanel(
    BuildContext context,
    RestaurantRepository repo,
  ) {
    final total = _allCustomers.where((c) => c.hasPhone).length;
    final repeat = _allCustomers
        .where((c) => c.hasPhone && c.orderCount > 1)
        .length;
    final withTags = _allCustomers
        .where((c) => c.hasPhone && c.tags.isNotEmpty)
        .length;
    final filteredCount = _filteredCount;
    final pageItems = _pagedCustomers;
    final totalPages = _totalPages;
    final from = filteredCount == 0 ? 0 : (_page * _pageSize) + 1;
    final to = filteredCount == 0
        ? 0
        : ((_page * _pageSize) + pageItems.length);

    return [
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.78,
        children: [
          StatCard(
            label: 'Clientes',
            value: '$total',
            icon: Icons.people_outline_rounded,
            accent: const Color(0xFF2563EB),
          ),
          StatCard(
            label: 'Recurrentes',
            value: '$repeat',
            icon: Icons.repeat_rounded,
            accent: AppTheme.brand,
          ),
          StatCard(
            label: 'Con etiquetas',
            value: '$withTags',
            icon: Icons.label_outline_rounded,
            accent: AppTheme.success,
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() {
                _query = v.trim();
                _page = 0;
              }),
              decoration: InputDecoration(
                hintText: 'Buscar nombre, teléfono, etiqueta...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _search.clear();
                          setState(() {
                            _query = '';
                            _page = 0;
                          });
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFFEDEAE6)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFFEDEAE6)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<_CrmSort>(
            tooltip: 'Ordenar',
            initialValue: _sort,
            onSelected: (v) => setState(() {
              _sort = v;
              _page = 0;
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _CrmSort.recent,
                child: Text('Más recientes'),
              ),
              PopupMenuItem(value: _CrmSort.name, child: Text('Nombre')),
              PopupMenuItem(value: _CrmSort.spent, child: Text('Mayor gasto')),
              PopupMenuItem(value: _CrmSort.orders, child: Text('Más pedidos')),
            ],
            child: Container(
              height: 52,
              width: 52,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEDEAE6)),
              ),
              child: const Icon(Icons.sort_rounded, color: AppTheme.ink),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: _exporting ? null : _exportExcel,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              height: 52,
              width: 52,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEDEAE6)),
              ),
              child: _exporting
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded, color: AppTheme.ink),
            ),
          ),
        ],
      ),
      const SectionHeader(title: 'Clientes registrados (con teléfono)'),
      if (_loadingCustomers)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (_customersError != null)
        EmptyState(
          icon: Icons.error_outline_rounded,
          title: 'No se pudo cargar',
          message: _customersError!,
        )
      else if (pageItems.isEmpty)
        const EmptyState(
          icon: Icons.person_search_outlined,
          title: 'Sin clientes',
          message:
              'Aparecen los clientes con número telefónico registrado, de todos los tiempos.',
        )
      else ...[
        ...pageItems.map(
          (c) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _CustomerCard(
              customer: c,
              onTap: () => _openDetail(context, c),
            ),
          ),
        ),
        const SizedBox(height: 6),
        _PaginationBar(
          from: from,
          to: to,
          total: filteredCount,
          page: _page + 1,
          totalPages: totalPages,
          onPrevious: _page > 0 ? () => _goToPage(_page - 1) : null,
          onNext:
              (_page + 1) < totalPages ? () => _goToPage(_page + 1) : null,
        ),
      ],
    ];
  }

  List<Widget> _buildVisitsPanel() {
    final anonymous = (_todayTotalVisits - _todayRegisteredVisits)
        .clamp(0, _todayTotalVisits);
    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppTheme.brand,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.visibility_rounded, color: Colors.white),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Visitas de hoy',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                  Text(
                    _loadingCounts ? '…' : '$_todayTotalVisits',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _loadingCounts ? null : _loadVisitCounts,
              icon: _loadingCounts
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, color: Colors.white),
              tooltip: 'Actualizar conteo',
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.25,
        children: [
          StatCard(
            label: 'Registrados hoy',
            value: _loadingCounts ? '…' : '$_todayRegisteredVisits',
            icon: Icons.verified_user_outlined,
            accent: const Color(0xFF2563EB),
          ),
          StatCard(
            label: 'Anónimos hoy',
            value: _loadingCounts ? '…' : '$anonymous',
            icon: Icons.person_off_outlined,
            accent: AppTheme.brand,
          ),
        ],
      ),
    ];
  }

  void _openDetail(BuildContext context, CustomerRecord customer) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CustomerDetailSheet(
        customer: customer,
        tenantId: _tenantId,
        onSaved: (updated) {
          setState(() {
            final idx = _allCustomers.indexWhere((c) => c.id == updated.id);
            if (idx >= 0) {
              final next = [..._allCustomers];
              next[idx] = updated;
              _allCustomers = next;
            }
          });
        },
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({required this.customer, required this.onTap});

  final CustomerRecord customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = customer.name.trim().isNotEmpty ? customer.name : 'Cliente';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEDEAE6)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppTheme.brand.withValues(alpha: 0.12),
                child: Text(
                  _initials(name),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.brandDark,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      customer.phone,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF78716C),
                      ),
                    ),
                    if (customer.tags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: customer.tags
                              .take(3)
                              .map(
                                (t) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.brand.withValues(
                                      alpha: 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    t,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.brandDark,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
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
                    formatCop(customer.totalSpent),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.brandDark,
                    ),
                  ),
                  Text(
                    '${customer.orderCount} pedido${customer.orderCount == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF78716C),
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

class _CustomerDetailSheet extends StatefulWidget {
  const _CustomerDetailSheet({
    required this.customer,
    required this.tenantId,
    required this.onSaved,
  });
  final CustomerRecord customer;
  final String tenantId;
  final ValueChanged<CustomerRecord> onSaved;

  @override
  State<_CustomerDetailSheet> createState() => _CustomerDetailSheetState();
}

class _CustomerDetailSheetState extends State<_CustomerDetailSheet> {
  final _tagController = TextEditingController();
  final _notesController = TextEditingController();
  bool _notesDirty = false;
  late CustomerRecord _customer;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _notesController.text = _customer.notes;
  }

  @override
  void dispose() {
    _tagController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  DocumentReference<Map<String, dynamic>> get _doc => FirebaseFirestore.instance
      .collection('tenants')
      .doc(widget.tenantId)
      .collection('customers')
      .doc(_customer.id);

  Future<void> _saveCustomer(CustomerRecord updated) async {
    setState(() => _customer = updated);
    widget.onSaved(updated);
    await _doc.set(updated.toJson(), SetOptions(merge: true));
  }

  Future<void> _openWhatsApp(
    String phone, {
    required String countryCode,
  }) async {
    final waPhone = whatsappNumberForCustomer(
      phone,
      restaurantCountryCode: countryCode,
    );
    if (waPhone == null) return;
    final uri = Uri.parse('https://wa.me/$waPhone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _createOrder(
    BuildContext context,
    CustomerRecord customer,
  ) async {
    Navigator.of(context).pop();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NewOrderScreen(
          initialCustomerName: customer.name,
          initialCustomerPhone: customer.phone,
          initialDeliveryAddress: customer.address,
          initialType: OrderType.table,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<RestaurantRepository>();
    final customer = _customer;
    if (!_notesDirty) _notesController.text = customer.notes;

    final normalized = customer.normalizedPhone;
    final orders = repo.orders.where((o) {
      return o.customerPhone.replaceAll(RegExp(r'\D'), '') == normalized;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final name = customer.name.trim().isNotEmpty ? customer.name : 'Cliente';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFE7E5E4),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: AppTheme.brand.withValues(alpha: 0.12),
                      child: Text(
                        _initials(name),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.brandDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.ink,
                            ),
                          ),
                          Text(
                            customer.phone,
                            style: const TextStyle(
                              fontSize: 14,
                              color: Color(0xFF78716C),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _openWhatsApp(
                        customer.phone,
                        countryCode: repo.settings.countryCode,
                      ),
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: const Text('WhatsApp'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _createOrder(context, customer),
                      icon: const Icon(
                        Icons.add_shopping_cart_rounded,
                        size: 18,
                      ),
                      label: const Text('Crear pedido'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _InfoChip(
                      icon: Icons.receipt_long_outlined,
                      label: '${customer.orderCount} pedidos',
                    ),
                    _InfoChip(
                      icon: Icons.payments_outlined,
                      label: formatCop(customer.totalSpent),
                    ),
                    _InfoChip(
                      icon: Icons.calendar_today_outlined,
                      label: 'Último: ${formatDateTime(customer.lastOrderAt)}',
                    ),
                  ],
                ),
                _InfoRow(
                  icon: Icons.location_on_outlined,
                  label: 'Dirección',
                  value: customer.address.isNotEmpty
                      ? customer.address
                      : 'No registrada',
                ),
                _InfoRow(
                  icon: Icons.history_rounded,
                  label: 'Cliente desde',
                  value: formatDateTime(customer.createdAt),
                ),
                if (customer.addresses.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Direcciones usadas',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF57534E),
                    ),
                  ),
                  const SizedBox(height: 4),
                  ...customer.addresses.map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '• $a',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF78716C),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const SectionHeader(title: 'Etiquetas'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...customer.tags.map(
                      (t) => InputChip(
                        label: Text(t),
                        onDeleted: () {
                          final next = [...customer.tags]..remove(t);
                          _saveCustomer(customer.copyWith(tags: next));
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tagController,
                        decoration: InputDecoration(
                          hintText: 'Nueva etiqueta',
                          filled: true,
                          fillColor: const Color(0xFFFAFAF9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFEDEAE6),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFEDEAE6),
                            ),
                          ),
                        ),
                        onSubmitted: (_) => _addTag(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _addTag,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'Notas'),
                TextField(
                  controller: _notesController,
                  maxLines: 3,
                  onChanged: (_) => _notesDirty = true,
                  decoration: InputDecoration(
                    hintText: 'Notas internas del cliente...',
                    filled: true,
                    fillColor: const Color(0xFFFAFAF9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFEDEAE6)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFEDEAE6)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonal(
                    onPressed: () async {
                      await _saveCustomer(
                        _customer.copyWith(notes: _notesController.text.trim()),
                      );
                      _notesDirty = false;
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Notas guardadas')),
                        );
                      }
                    },
                    child: const Text('Guardar notas'),
                  ),
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'Historial de pedidos'),
                if (orders.isEmpty)
                  const Text(
                    'Sin pedidos registrados.',
                    style: TextStyle(color: Color(0xFF78716C)),
                  )
                else
                  ...orders.map(
                    (o) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAFAF9),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFEDEAE6)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  o.code,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.ink,
                                  ),
                                ),
                                Text(
                                  '${formatDateTime(o.createdAt)} · ${o.status.label}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF78716C),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            formatCop(o.total),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppTheme.brandDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _addTag() {
    final tag = _tagController.text.trim();
    if (tag.isEmpty) return;
    if (_customer.tags.any((t) => t.toLowerCase() == tag.toLowerCase())) {
      _tagController.clear();
      return;
    }
    _saveCustomer(_customer.copyWith(tags: [..._customer.tags, tag]));
    _tagController.clear();
  }
}

class _PaginationBar extends StatelessWidget {
  const _PaginationBar({
    required this.from,
    required this.to,
    required this.total,
    required this.page,
    required this.totalPages,
    required this.onPrevious,
    required this.onNext,
  });

  final int from;
  final int to;
  final int total;
  final int page;
  final int totalPages;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Mostrando $from-$to de $total',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF57534E)),
            ),
          ),
          IconButton(
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
            tooltip: 'Anterior',
          ),
          Text(
            '$page / $totalPages',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
            tooltip: 'Siguiente',
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F4),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF57534E)),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF57534E),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF78716C)),
          const SizedBox(width: 8),
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF78716C)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelChip extends StatelessWidget {
  const _PanelChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? AppTheme.brand : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppTheme.brand : const Color(0xFFEDEAE6),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : AppTheme.ink,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppTheme.ink,
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.22)
                        : AppTheme.brand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : AppTheme.brandDark,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
}
