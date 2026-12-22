import 'dart:async';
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

enum _CustomerFilter { all, repeat, tagged }

enum _VisitFilter { all, registered, anonymous }

class _VisitDayStat {
  const _VisitDayStat({
    required this.dayKey,
    required this.total,
    required this.registered,
  });
  final String dayKey;
  final int total;
  final int registered;
  int get anonymous => (total - registered).clamp(0, total);
}

class CrmScreen extends StatefulWidget {
  const CrmScreen({super.key});

  @override
  State<CrmScreen> createState() => _CrmScreenState();
}

class _CrmScreenState extends State<CrmScreen> {
  final _search = TextEditingController();
  String _query = '';
  _CrmSort _sort = _CrmSort.recent;
  _CustomerFilter _filter = _CustomerFilter.all;
  _VisitFilter _visitFilter = _VisitFilter.all;
  bool _showVisits = false;
  bool _exporting = false;

  static const int _pageSize = 15;
  bool _loadingCustomers = true;
  bool _loadingCounts = true;
  String? _customersError;
  List<CustomerRecord> _allCustomers = const [];
  List<CustomerRecord> _remoteCustomers = const [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _customersSub;
  RestaurantRepository? _repo;
  int _page = 0;
  int _totalCustomers = 0;

  int _todayTotalVisits = 0;
  int _todayRegisteredVisits = 0;
  int _yesterdayTotalVisits = 0;
  int _yesterdayRegisteredVisits = 0;
  List<_VisitDayStat> _visitSeries = const [];
  DateTime? _visitsUpdatedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final repo = context.read<RestaurantRepository>();
      _repo = repo;
      repo.addListener(_onRepoChanged);
      _subscribeCustomers();
      _loadVisitCounts();
    });
  }

  @override
  void dispose() {
    _customersSub?.cancel();
    _repo?.removeListener(_onRepoChanged);
    _search.dispose();
    super.dispose();
  }

  void _onRepoChanged() {
    if (!mounted) return;
    final resolved = _mergeCustomers(_remoteCustomers);
    setState(() {
      _allCustomers = resolved;
      _totalCustomers = resolved.length;
    });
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

  DateTime _bogotaDate(DateTime now) {
    final bogota = now.toUtc().subtract(const Duration(hours: 5));
    return DateTime(bogota.year, bogota.month, bogota.day);
  }

  String _dayKeyFromDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _shortDayLabel(String dayKey) {
    final parts = dayKey.split('-');
    if (parts.length != 3) return dayKey;
    return '${parts[2]}/${parts[1]}';
  }

  String _customerKey(CustomerRecord c) {
    final normalized = c.normalizedPhone;
    return normalized.isNotEmpty ? normalized : c.id;
  }

  /// Combina los clientes de Firestore con los ya cargados en el repo. Así no
  /// desaparecen clientes legacy (sin `lastOrderAt`/`normalizedPhone`) ni los
  /// que aún no se han sincronizado desde la caché local.
  List<CustomerRecord> _mergeCustomers(List<CustomerRecord> remote) {
    final repo = context.read<RestaurantRepository>();
    final byKey = <String, CustomerRecord>{};
    for (final c in [...remote, ...repo.crmCustomers]) {
      if (!c.hasPhone) continue;
      final key = _customerKey(c);
      final existing = byKey[key];
      if (existing == null || c.updatedAt.isAfter(existing.updatedAt)) {
        byKey[key] = c;
      }
    }
    return byKey.values.toList()
      ..sort((a, b) => b.lastOrderAt.compareTo(a.lastOrderAt));
  }

  List<CustomerRecord> _mapCustomerDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs
        .map((d) {
          final data = Map<String, dynamic>.from(d.data());
          data['id'] = (data['id'] as String?)?.trim().isNotEmpty == true
              ? data['id']
              : d.id;
          return CustomerRecord.fromJson(data);
        })
        .where((c) => c.hasPhone)
        .toList();
  }

  Future<List<CustomerRecord>> _fetchCustomers(Source source) async {
    // Sin orderBy: Firestore excluye de la consulta los documentos que no
    // tienen el campo ordenado (p. ej. clientes legacy sin `lastOrderAt`).
    // El orden se aplica en memoria en `_filtered`.
    final snap = await _customersRef.get(GetOptions(source: source));
    return _mapCustomerDocs(snap.docs);
  }

  void _applyResolvedCustomers(List<CustomerRecord> resolved) {
    final totalPages = resolved.isEmpty
        ? 1
        : ((resolved.length - 1) ~/ _pageSize) + 1;
    final maxPage = totalPages - 1;
    setState(() {
      _allCustomers = resolved;
      _totalCustomers = resolved.length;
      _loadingCustomers = false;
      _customersError = null;
      if (_page > maxPage) _page = maxPage;
    });
  }

  /// Escucha la colección de clientes en tiempo real (snapshots). Incluye
  /// eventos de caché local, por lo que sigue funcionando offline.
  void _subscribeCustomers() {
    setState(() {
      _loadingCustomers = true;
      _customersError = null;
    });
    _customersSub?.cancel();
    _customersSub = _customersRef.snapshots().listen(
      (snap) {
        if (!mounted) return;
        _remoteCustomers = _mapCustomerDocs(snap.docs);
        _applyResolvedCustomers(_mergeCustomers(_remoteCustomers));
      },
      onError: (Object error) async {
        // Fallback a cache nativa si el stream falla.
        try {
          final cached = await _fetchCustomers(Source.cache);
          if (!mounted) return;
          _remoteCustomers = cached;
          _applyResolvedCustomers(_mergeCustomers(cached));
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
      },
    );
  }

  /// Fuerza una lectura desde servidor al hacer pull-to-refresh. La vista en
  /// tiempo real sigue activa y mantiene los datos si no hay conexión.
  Future<void> _refreshCustomers() async {
    try {
      final remote = await _fetchCustomers(Source.server);
      if (!mounted) return;
      _remoteCustomers = remote;
      _applyResolvedCustomers(_mergeCustomers(remote));
    } catch (_) {
      // Sin red: se conserva la última vista del listener/caché.
    }
  }

  Future<void> _loadVisitCounts() async {
    setState(() => _loadingCounts = true);
    try {
      final today = _bogotaDate(DateTime.now());
      final start = today.subtract(const Duration(days: 14));
      final startKey = _dayKeyFromDate(start);
      final snap = await _visitsRef
          .where('dayKey', isGreaterThanOrEqualTo: startKey)
          .get(const GetOptions(source: Source.serverAndCache));

      final byDay = <String, _VisitDayStat>{};
      for (final doc in snap.docs) {
        final data = doc.data();
        final dayKey = (data['dayKey'] as String?)?.trim() ?? '';
        if (dayKey.isEmpty) continue;
        final registered = data['registered'] == true;
        final prev = byDay[dayKey];
        byDay[dayKey] = _VisitDayStat(
          dayKey: dayKey,
          total: (prev?.total ?? 0) + 1,
          registered: (prev?.registered ?? 0) + (registered ? 1 : 0),
        );
      }

      final series = <_VisitDayStat>[];
      for (var i = 0; i < 15; i++) {
        final day = start.add(Duration(days: i));
        final key = _dayKeyFromDate(day);
        series.add(byDay[key] ?? _VisitDayStat(dayKey: key, total: 0, registered: 0));
      }

      final todayKey = _dayKeyFromDate(today);
      final yesterdayKey = _dayKeyFromDate(today.subtract(const Duration(days: 1)));
      final todayStat = byDay[todayKey] ?? const _VisitDayStat(dayKey: '', total: 0, registered: 0);
      final yStat = byDay[yesterdayKey] ?? const _VisitDayStat(dayKey: '', total: 0, registered: 0);

      if (!mounted) return;
      setState(() {
        _visitSeries = series;
        _todayTotalVisits = todayStat.total;
        _todayRegisteredVisits = todayStat.registered;
        _yesterdayTotalVisits = yStat.total;
        _yesterdayRegisteredVisits = yStat.registered;
        _visitsUpdatedAt = DateTime.now();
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
      switch (_filter) {
        case _CustomerFilter.all:
          break;
        case _CustomerFilter.repeat:
          if (c.orderCount <= 1) return false;
          break;
        case _CustomerFilter.tagged:
          if (c.tags.isEmpty) return false;
          break;
      }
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

  void _setFilter(_CustomerFilter filter) {
    setState(() {
      _filter = _filter == filter ? _CustomerFilter.all : filter;
      _page = 0;
    });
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
            _refreshCustomers(),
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
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          _CrmFilterCard(
            label: 'Clientes',
            value: '$total',
            icon: Icons.people_outline_rounded,
            accent: const Color(0xFF2563EB),
            selected: _filter == _CustomerFilter.all,
            onTap: () => _setFilter(_CustomerFilter.all),
          ),
          _CrmFilterCard(
            label: 'Recurrentes',
            value: '$repeat',
            icon: Icons.repeat_rounded,
            accent: AppTheme.brand,
            selected: _filter == _CustomerFilter.repeat,
            onTap: () => _setFilter(_CustomerFilter.repeat),
          ),
          _CrmFilterCard(
            label: 'Con etiquetas',
            value: '$withTags',
            icon: Icons.label_outline_rounded,
            accent: AppTheme.success,
            selected: _filter == _CustomerFilter.tagged,
            onTap: () => _setFilter(_CustomerFilter.tagged),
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
    final rate = _todayTotalVisits == 0
        ? 0.0
        : (_todayRegisteredVisits / _todayTotalVisits) * 100;
    final yesterdayRate = _yesterdayTotalVisits == 0
        ? 0.0
        : (_yesterdayRegisteredVisits / _yesterdayTotalVisits) * 100;

    final last7 = _visitSeries.length >= 7
        ? _visitSeries.sublist(_visitSeries.length - 7)
        : _visitSeries;
    final prev7 = _visitSeries.length >= 14
        ? _visitSeries.sublist(_visitSeries.length - 14, _visitSeries.length - 7)
        : const <_VisitDayStat>[];
    final last7Total = last7.fold<int>(0, (s, d) => s + d.total);
    final prev7Total = prev7.fold<int>(0, (s, d) => s + d.total);
    final last7Reg = last7.fold<int>(0, (s, d) => s + d.registered);
    final prev7Reg = prev7.fold<int>(0, (s, d) => s + d.registered);

    String trendLabel(int current, int previous) {
      if (previous == 0 && current == 0) return 'Sin cambio';
      if (previous == 0) return '+$current vs periodo anterior';
      final diff = current - previous;
      final pct = ((diff / previous) * 100).round();
      final sign = diff > 0 ? '+' : '';
      return '$sign$pct% vs 7 días previos';
    }

    IconData trendIcon(int current, int previous) {
      if (current > previous) return Icons.trending_up_rounded;
      if (current < previous) return Icons.trending_down_rounded;
      return Icons.trending_flat_rounded;
    }

    Color trendColor(int current, int previous) {
      if (current > previous) return const Color(0xFF16A34A);
      if (current < previous) return const Color(0xFFDC2626);
      return const Color(0xFF78716C);
    }

    int selectedTodayValue() {
      switch (_visitFilter) {
        case _VisitFilter.all:
          return _todayTotalVisits;
        case _VisitFilter.registered:
          return _todayRegisteredVisits;
        case _VisitFilter.anonymous:
          return anonymous;
      }
    }

    final selectedSeries = _visitSeries
        .map((d) {
          switch (_visitFilter) {
            case _VisitFilter.all:
              return d.total;
            case _VisitFilter.registered:
              return d.registered;
            case _VisitFilter.anonymous:
              return d.anonymous;
          }
        })
        .toList();
    final maxSeries = selectedSeries.isEmpty
        ? 1
        : selectedSeries.reduce((a, b) => a > b ? a : b);
    final safeMax = maxSeries <= 0 ? 1 : maxSeries;

    final updatedText = _visitsUpdatedAt == null
        ? 'Sin actualizar'
        : 'Actualizado ${formatDateTime(_visitsUpdatedAt!)}';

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
                    _loadingCounts && _visitsUpdatedAt == null
                        ? '…'
                        : '${selectedTodayValue()}',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tasa de registro: ${rate.toStringAsFixed(0)}% · Ayer: ${yesterdayRate.toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.85),
                      fontWeight: FontWeight.w500,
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
              tooltip: 'Actualizar',
            ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: Text(
          updatedText,
          style: const TextStyle(fontSize: 11, color: Color(0xFF78716C)),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          _CrmFilterCard(
            label: 'Todas',
            value: _loadingCounts && _visitsUpdatedAt == null ? '…' : '$_todayTotalVisits',
            icon: Icons.visibility_outlined,
            accent: AppTheme.brand,
            selected: _visitFilter == _VisitFilter.all,
            onTap: () => setState(() => _visitFilter = _VisitFilter.all),
          ),
          _CrmFilterCard(
            label: 'Registradas',
            value: _loadingCounts && _visitsUpdatedAt == null
                ? '…'
                : '$_todayRegisteredVisits',
            icon: Icons.verified_user_outlined,
            accent: const Color(0xFF2563EB),
            selected: _visitFilter == _VisitFilter.registered,
            onTap: () => setState(() => _visitFilter = _VisitFilter.registered),
          ),
          _CrmFilterCard(
            label: 'Anónimas',
            value: _loadingCounts && _visitsUpdatedAt == null ? '…' : '$anonymous',
            icon: Icons.person_off_outlined,
            accent: const Color(0xFF78716C),
            selected: _visitFilter == _VisitFilter.anonymous,
            onTap: () => setState(() => _visitFilter = _VisitFilter.anonymous),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFEDEAE6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Tendencia últimos 15 días',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                Icon(trendIcon(last7Total, prev7Total),
                    size: 16, color: trendColor(last7Total, prev7Total)),
                const SizedBox(width: 4),
                Text(
                  trendLabel(last7Total, prev7Total),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: trendColor(last7Total, prev7Total),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '7 días: $last7Total visitas ($last7Reg registradas) · 7 previos: $prev7Total',
              style: const TextStyle(fontSize: 11, color: Color(0xFF78716C)),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 140,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < _visitSeries.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${selectedSeries[i]}',
                              style: const TextStyle(
                                fontSize: 8,
                                color: Color(0xFF78716C),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              height: (selectedSeries[i] / safeMax) * 90,
                              constraints: const BoxConstraints(minHeight: 3),
                              decoration: BoxDecoration(
                                color: i == _visitSeries.length - 1
                                    ? AppTheme.brand
                                    : AppTheme.brand.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _shortDayLabel(_visitSeries[i].dayKey).split('/').first,
                              style: TextStyle(
                                fontSize: 8,
                                color: i == _visitSeries.length - 1
                                    ? AppTheme.brandDark
                                    : const Color(0xFFA8A29E),
                                fontWeight: i == _visitSeries.length - 1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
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

class _CrmFilterCard extends StatelessWidget {
  const _CrmFilterCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          constraints: const BoxConstraints(minWidth: 96),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.10) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : const Color(0xFFEDEAE6),
              width: selected ? 1.4 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x061C1917),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: accent),
              const SizedBox(height: 6),
              Text(
                value,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                  height: 1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: selected ? accent : const Color(0xFF78716C),
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
