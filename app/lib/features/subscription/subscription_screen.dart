import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/api_transport.dart';
import '../../core/data/repository.dart';
import '../../core/services/auth_service.dart';
import '../../core/theme/app_theme.dart';
import 'plan_detail_screen.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, this.locked = false, this.blockMessage = ''});

  final bool locked;
  final String blockMessage;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  static const _whatsappUrl =
      'https://wa.me/573125866072?text=Hola%2C%20quiero%20informaci%C3%B3n%20sobre%20mi%20suscripci%C3%B3n%20de%20Restaurante%20Man%C3%ADa';

  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _subscription;
  Map<String, dynamic>? _plansConfig;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<RestaurantRepository>();
      final tenantId = repo.tenantId;
      final projectId = FirestoreTransport.defaultProjectId;
      final apiKey = AuthService.firebaseApiKey;
      final base =
          'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents';
      final headers = <String, String>{'Accept': 'application/json'};
      final keyQuery = apiKey.isNotEmpty ? '?key=$apiKey' : '';

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final tenantUri = Uri.parse('$base/tenants/$tenantId$keyQuery');
        final plansUri = Uri.parse('$base/subscriptionPlans/config$keyQuery');
        final results = await Future.wait([
          _getJson(client, tenantUri, headers),
          _getJson(client, plansUri, headers),
        ]);
        final tenantDoc = results[0];
        final plansDoc = results[1];
        final tenantFields = _docFields(tenantDoc);
        final sub = _asMap(tenantFields['subscription']);
        final plansFields = _docFields(plansDoc);
        if (!mounted) return;
        setState(() {
          _subscription = sub;
          _plansConfig = plansFields.isNotEmpty ? plansFields : null;
          _loading = false;
        });
        unawaited(context.read<RestaurantRepository>().refreshSubscriptionStatus());
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar la suscripción.';
        _loading = false;
      });
      unawaited(context.read<RestaurantRepository>().refreshSubscriptionStatus());
    }
  }

  static Future<Map<String, dynamic>?> _getJson(
    HttpClient client,
    Uri uri,
    Map<String, String> headers,
  ) async {
    final req = await client.getUrl(uri);
    headers.forEach(req.headers.set);
    final res = await req.close();
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    final body = await utf8.decoder.bind(res).join();
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  static Map<String, dynamic> _docFields(Map<String, dynamic>? doc) {
    final fields = doc?['fields'];
    if (fields is! Map) return const {};
    return _decodeFields(Map<String, dynamic>.from(fields));
  }

  static Map<String, dynamic> _decodeFields(Map<String, dynamic> fields) {
    final out = <String, dynamic>{};
    for (final entry in fields.entries) {
      out[entry.key] = _decodeValue(entry.value);
    }
    return out;
  }

  static dynamic _decodeValue(dynamic value) {
    if (value is! Map) return null;
    final v = Map<String, dynamic>.from(value);
    if (v.containsKey('stringValue')) return v['stringValue']?.toString();
    if (v.containsKey('integerValue')) return int.tryParse('${v['integerValue']}') ?? v['integerValue'];
    if (v.containsKey('doubleValue')) return (v['doubleValue'] as num?)?.toDouble();
    if (v.containsKey('booleanValue')) return v['booleanValue'] == true;
    if (v.containsKey('nullValue')) return null;
    if (v.containsKey('timestampValue')) return v['timestampValue']?.toString();
    if (v.containsKey('mapValue')) {
      final fields = (v['mapValue'] as Map?)?['fields'];
      if (fields is Map) return _decodeFields(Map<String, dynamic>.from(fields));
      return <String, dynamic>{};
    }
    if (v.containsKey('arrayValue')) {
      final values = (v['arrayValue'] as Map?)?['values'];
      if (values is List) return values.map(_decodeValue).toList();
      return const [];
    }
    return null;
  }

  static Map<String, dynamic>? _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return null;
  }

  static DateTime? _parseDate(dynamic v) {
    if (v is! String || v.trim().isEmpty) return null;
    return DateTime.tryParse(v);
  }

  static String _fmtDate(dynamic v) {
    final d = _parseDate(v);
    if (d == null) return '-';
    final local = d.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${p2(local.month)}-${p2(local.day)} ${p2(local.hour)}:${p2(local.minute)}';
  }

  static int? _daysRemaining(DateTime? end) {
    if (end == null) return null;
    final diff = end.toLocal().difference(DateTime.now());
    final days = (diff.inMilliseconds / 86400000).ceil();
    return days < 0 ? 0 : days;
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'trialing':
        return 'Prueba';
      case 'active':
        return 'Activa';
      case 'grace':
        return 'Gracia';
      case 'blocked':
        return 'Bloqueada';
      case 'free':
        return 'Gratis';
      default:
        return status.isEmpty ? 'Sin suscripción' : status;
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'active':
      case 'free':
        return const Color(0xFF10B981);
      case 'trialing':
        return const Color(0xFF3B82F6);
      case 'grace':
        return const Color(0xFFF59E0B);
      case 'blocked':
        return const Color(0xFFEF4444);
      default:
        return const Color(0xFF78716C);
    }
  }

  Future<void> _openWhatsApp() async {
    final uri = Uri.parse(_whatsappUrl);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir WhatsApp. Escribe al +57 312 586 6072')),
      );
    }
  }

  void _confirmLogout(RestaurantRepository repo) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Deseas cerrar sesión?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              repo.logout();
            },
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<RestaurantRepository>();
    final restaurantName = repo.settings.name.isNotEmpty ? repo.settings.name : repo.tenantId;
    final locked = widget.locked;
    final blockMessage = widget.blockMessage.isNotEmpty
        ? widget.blockMessage
        : 'Tu membresía ha vencido/bloqueada. Actívala para seguir disfrutando del servicio.';

    final sub = _subscription;
    final status = (sub?['status']?.toString() ?? '').trim();
    final hasSub = sub != null && status.isNotEmpty;
    final effectiveStatus = hasSub ? status : 'none';
    final trialEnds = _parseDate(sub?['trialEndsAt']);
    final activeUntil = _parseDate(sub?['activeUntil']);
    final graceEnds = _parseDate(sub?['graceEndsAt']);
    final relevantEnd = status == 'trialing'
        ? trialEnds
        : status == 'active'
            ? activeUntil
            : status == 'grace'
                ? graceEnds
                : null;
    final days = _daysRemaining(relevantEnd);

    final plans = _asMap(_plansConfig?['plans']) ?? const {};
    final currency = (_plansConfig?['currency'] ?? sub?['currency'] ?? 'COP').toString();
    final tierRaw = (sub?['tier']?.toString().trim().toLowerCase() ?? 'premium');
    final tierLabel = tierRaw == 'basic' ? 'Básico' : 'Premium';
    final tierDetail = tierRaw == 'basic'
        ? 'Sin inventario operativo (stock/pérdidas deshabilitados).'
        : 'Incluye inventario operativo (stock y pérdidas).';
    String planPrice(String key, String fallback) {
      final p = _asMap(plans[key]);
      final dynamic byTier = tierRaw == 'basic'
          ? (p == null ? null : p['basicPrice'])
          : (p == null ? null : p['premiumPrice']);
      final dynamic price = byTier is num ? byTier : (p == null ? null : p['price']);
      if (price is num) return '$currency \$${price.toStringAsFixed(0)}';
      return fallback;
    }

    final infoRows = <Widget>[
      if (hasSub) _InfoRow(label: 'Tier', value: tierLabel),
      if (hasSub && (sub['plan']?.toString().trim().isNotEmpty ?? false))
        _InfoRow(label: 'Plan', value: sub['plan'].toString()),
      if (days != null) _InfoRow(label: 'Días restantes', value: '$days días'),
      if (sub?['trialEndsAt']?.toString().trim().isNotEmpty ?? false)
        _InfoRow(label: 'Trial termina', value: _fmtDate(sub?['trialEndsAt'])),
      if (sub?['activeUntil']?.toString().trim().isNotEmpty ?? false)
        _InfoRow(label: 'Activo hasta', value: _fmtDate(sub?['activeUntil'])),
      if (sub?['graceEndsAt']?.toString().trim().isNotEmpty ?? false)
        _InfoRow(label: 'Gracia termina', value: _fmtDate(sub?['graceEndsAt'])),
      if (sub?['blockedAt']?.toString().trim().isNotEmpty ?? false)
        _InfoRow(label: 'Bloqueado el', value: _fmtDate(sub?['blockedAt'])),
      if (sub?['reason']?.toString().trim().isNotEmpty ?? false)
        _InfoRow(label: 'Motivo', value: sub!['reason'].toString()),
      if (sub?['price'] is num)
        _InfoRow(label: 'Precio (informativo)', value: '${(sub?['currency'] ?? 'COP')} \$${(sub!['price'] as num).toStringAsFixed(0)}'),
      _InfoRow(label: 'Inventario', value: tierDetail),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('Suscripción — $restaurantName', overflow: TextOverflow.ellipsis),
        automaticallyImplyLeading: !locked,
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => _confirmLogout(repo),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            if (locked) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lock_outline_rounded, color: Color(0xFFDC2626)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Acceso bloqueado', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF991B1B))),
                          const SizedBox(height: 4),
                          Text(blockMessage, style: const TextStyle(fontSize: 12.5, color: Color(0xFF7F1D1D))),
                          const SizedBox(height: 4),
                          const Text('Cuando el plan vuelva a estar activo, esta pantalla se desbloqueará automáticamente.', style: TextStyle(fontSize: 11.5, color: Color(0xFF991B1B))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFEDEAE6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.workspace_premium_outlined, color: AppTheme.brandDark),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Tu suscripción', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.ink)),
                      ),
                      if (_loading)
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      else
                        IconButton(onPressed: _load, icon: const Icon(Icons.refresh, size: 20), tooltip: 'Actualizar'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_error != null)
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
                  if (!hasSub && !_loading)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFDE68A))),
                      child: const Text('Sin suscripción registrada. Contacta a Software Manía para asignar prueba o plan.', style: TextStyle(fontSize: 12, color: Color(0xFF92400E))),
                    ),
                  if (!locked)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('Mantén tu suscripción activa para seguir disfrutando del servicio sin interrupciones.', style: TextStyle(fontSize: 11.5, color: Color(0xFF78716C))),
                    ),
                  Row(
                    children: [
                      const Text('Estado: ', style: TextStyle(fontSize: 12, color: Color(0xFF78716C))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: _statusColor(effectiveStatus).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                        child: Text(_statusLabel(effectiveStatus), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _statusColor(effectiveStatus))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...infoRows,
                ],
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Servicios disponibles (${tierLabel.toLowerCase()})', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.ink)),
            ),
            const SizedBox(height: 8),
            _PlanCard(
              title: 'Básico',
              price: tierRaw == 'basic' ? 'Plan actual' : 'Sin inventario',
              detail: 'POS, pedidos, caja y reportes. Sin inventario operativo.',
              icon: Icons.inventory_2_outlined,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlanDetailScreen(
                    tier: 'basic',
                    currentTier: tierRaw,
                    currency: currency,
                    prices: plans,
                  ),
                ),
              ),
            ),
            _PlanCard(
              title: 'Premium',
              price: tierRaw == 'premium' ? 'Plan actual' : 'Con inventario',
              detail: 'Todo lo de Básico + inventario, stock y pérdidas.',
              icon: Icons.workspace_premium_outlined,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlanDetailScreen(
                    tier: 'premium',
                    currentTier: tierRaw,
                    currency: currency,
                    prices: plans,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.brand.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.brand.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Contacto de soporte', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.ink)),
                  const SizedBox(height: 6),
                  const Text(
                    'Si necesitas activar, renovar o resolver una novedad con tu suscripción, escríbenos por WhatsApp.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF57534E)),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _openWhatsApp,
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('WhatsApp +57 312 586 6072'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF78716C)))),
          const SizedBox(width: 12),
          Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.ink))),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.title, required this.price, required this.detail, required this.icon, this.onTap});
  final String title;
  final String price;
  final String detail;
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final card = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppTheme.brand.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 19, color: AppTheme.brandDark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.ink)),
                Text(detail, style: const TextStyle(fontSize: 10.5, color: Color(0xFF78716C))),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(price, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.brandDark)),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFFA8A29E)),
          ],
        ],
      ),
    );
    if (onTap == null) return card;
    return Padding(
      padding: const EdgeInsets.only(bottom: 0),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: card,
        ),
      ),
    );
  }
}
