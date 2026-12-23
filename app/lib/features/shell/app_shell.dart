import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/repository.dart';
import '../../core/models/app_tab.dart';
import '../../core/models/role.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/web_notification_sound_stub.dart'
    if (dart.library.html) '../../core/services/web_notification_sound_web.dart'
    as web_sound;
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../crm/crm_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../inventory/inventory_screen.dart';
import '../more/more_screen.dart';
import '../notifications/notifications_screen.dart';
import '../orders/orders_screen.dart';
import '../reports/reports_screen.dart';
import '../subscription/subscription_screen.dart';
import '../tables/tables_screen.dart';
import '../update/force_update_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  String _ordersFilter = 'toCollect';
  RestaurantRepository? _notificationRepository;
  DateTime? _lastBackAt;
  Timer? _subscriptionTimer;
  StreamSubscription<NotificationEvent>? _notificationEventsSub;
  bool _initialRefreshDone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = context.read<RestaurantRepository>();
    if (identical(repository, _notificationRepository)) return;
    _notificationRepository?.notificationTarget.removeListener(
      _onNotificationTarget,
    );
    _notificationRepository = repository;
    final target = repository.notificationTarget;
    target.addListener(_onNotificationTarget);
    _notificationEventsSub ??=
        NotificationService.instance.events.listen(_onNotificationEvent);
    if (!_initialRefreshDone) {
      _initialRefreshDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(repository.refreshOperational());
      });
    }
    final pending = target.value;
    if (pending != null) {
      target.value = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _applyNotificationTarget(pending);
      });
    }
    _subscriptionTimer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      final repo = _notificationRepository;
      if (repo != null) {
        unawaited(repo.refreshSubscriptionStatus());
        unawaited(repo.refreshAppVersionStatus());
      }
    });
    if (repository.subscriptionCheckedAt == null) {
      unawaited(repository.refreshSubscriptionStatus());
    }
    if (repository.appVersionCheckedAt == null) {
      unawaited(repository.refreshAppVersionStatus());
    }
  }

  @override
  void dispose() {
    _subscriptionTimer?.cancel();
    _notificationEventsSub?.cancel();
    _notificationRepository?.notificationTarget.removeListener(
      _onNotificationTarget,
    );
    super.dispose();
  }

  void _onNotificationTarget() {
    final repository = _notificationRepository;
    if (repository == null) return;
    final target = repository.notificationTarget.value;
    if (target == null) return;
    repository.notificationTarget.value = null;
    _applyNotificationTarget(target);
  }

  void _onNotificationEvent(NotificationEvent event) {
    if (!mounted) return;
    if (!kIsWeb) return;
    final tone = NotificationService.instance.preferences.toneFor(event.type);
    unawaited(web_sound.playWebNotificationTone(tone.value));
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${event.title}: ${event.body}'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          showCloseIcon: true,
          closeIconColor: Colors.white,
          action: SnackBarAction(
            label: 'Ver',
            onPressed: () {
              _applyNotificationTarget(
                NotificationTarget(
                  type: event.type,
                  orderFilter: event.type.orderFilter,
                  orderId: event.orderId,
                ),
              );
            },
          ),
        ),
      );
  }

  void _applyNotificationTarget(NotificationTarget target) {
    if (!mounted) return;
    switch (target.type) {
      case AppNotificationType.newOrder:
      case AppNotificationType.orderReady:
      case AppNotificationType.paidOrder:
      case AppNotificationType.callWaiter:
        _openOrders(target.orderFilter);
      case AppNotificationType.lowStock:
      case AppNotificationType.outOfStock:
        final repo = context.read<RestaurantRepository>();
        if (!repo.hasInventoryFeature) {
          _navigate(AppTab.dashboard);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const InventoryScreen(showAppBar: true),
          ),
        );
      case AppNotificationType.shiftClosed:
        final hasReports = _destinationsFor(
          context.read<RestaurantRepository>().role ?? UserRole.admin,
        ).any((item) => item.tab == AppTab.reports);
        if (hasReports) {
          _navigate(AppTab.reports);
        } else {
          _navigate(AppTab.dashboard);
        }
    }
  }

  /// En la pantalla principal el botón «Atrás» no debe cerrar la app de golpe:
  /// el primer aviso muestra un toast y el segundo dentro de 2s la cierra.
  void _onPopInvoked(bool didPop, Object? result) {
    if (didPop) return;
    final now = DateTime.now();
    final last = _lastBackAt;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      unawaited(SystemNavigator.pop());
      return;
    }
    _lastBackAt = now;
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Presiona volver nuevamente para cerrar'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  void _navigate(AppTab tab) {
    final destinations = _destinationsFor(
      context.read<RestaurantRepository>().role ?? UserRole.admin,
    );
    final target = destinations.indexWhere((item) => item.tab == tab);
    if (target >= 0) setState(() => _index = target);
  }

  /// Abre Pedidos aplicando el filtro de la tarjeta tocada en el Inicio.
  void _openOrders(String filter) {
    setState(() {
      _ordersFilter = filter;
      _navigate(AppTab.orders);
    });
  }

  List<_Destination> _destinationsFor(UserRole role) {
    final dashboard = _Destination(
      tab: AppTab.dashboard,
      label: 'Inicio',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      builder: () =>
          DashboardScreen(onNavigate: _navigate, onOpenOrders: _openOrders),
    );
    final orders = _Destination(
      tab: AppTab.orders,
      label: 'Pedidos',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long_rounded,
      builder: () => OrdersScreen(initialFilter: _ordersFilter),
    );
    final tables = _Destination(
      tab: AppTab.tables,
      label: 'Mesas',
      icon: Icons.table_restaurant_outlined,
      selectedIcon: Icons.table_restaurant_rounded,
      builder: () => const TablesScreen(),
    );
    final reports = _Destination(
      tab: AppTab.reports,
      label: 'Reportes',
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart_rounded,
      builder: () => const ReportsScreen(),
    );
    final more = _Destination(
      tab: AppTab.more,
      label: 'Más',
      icon: Icons.grid_view_outlined,
      selectedIcon: Icons.grid_view_rounded,
      builder: () => const MoreScreen(),
    );
    final crm = _Destination(
      tab: AppTab.crm,
      label: 'CRM',
      icon: Icons.people_outline_rounded,
      selectedIcon: Icons.people_rounded,
      builder: () => const CrmScreen(),
    );
    // Los administradores ajustan los avisos desde Más → Configuración; el
    // acceso directo queda reservado al resto de perfiles.
    final notifications = _Destination(
      tab: AppTab.notifications,
      label: 'Notificaciones',
      icon: Icons.notifications_none_rounded,
      selectedIcon: Icons.notifications_rounded,
      builder: () => const NotificationsScreen(),
    );

    return switch (role) {
      UserRole.admin => [dashboard, orders, tables, crm, more],
      UserRole.cashier => [dashboard, orders, tables, reports, notifications],
      UserRole.waiter => [dashboard, tables, orders, notifications],
      UserRole.cook => [dashboard, orders, tables, notifications],
    };
  }

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<RestaurantRepository>();
    if (repository.forceUpdateRequired) {
      return ForceUpdateScreen(
        message: repository.updateMessage,
        downloadUrl: repository.updateDownloadUrl,
        latestVersion: repository.latestVersionLabel,
      );
    }
    if (repository.isSubscriptionBlocked) {
      return PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Tu membresía está vencida/bloqueada. Actívala para continuar.'),
                duration: Duration(seconds: 2),
              ),
            );
        },
        child: SubscriptionScreen(
          locked: true,
          blockMessage: repository.subscriptionBlockMessage,
        ),
      );
    }
    final role = repository.role ?? UserRole.admin;
    final destinations = _destinationsFor(role);
    final index = _index < destinations.length ? _index : 0;
    final destination = destinations[index];
    final navDestinations = destinations;
    final navIndex = navDestinations.indexWhere(
      (item) => item.tab == destination.tab,
    );

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(destination.label),
              Text(
                '${role.label} · ${repository.currentUser?.name ?? ''}',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF78716C),
                ),
              ),
              Text(
                'Restaurante: ${repository.settings.name}',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFFA8A29E),
                ),
              ),
            ],
          ),
          actions: [
            if (kIsWeb)
              IconButton(
                tooltip: 'Actualizar datos',
                onPressed: repository.isSyncing
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(
                              content: Text('Actualizando datos...'),
                              duration: Duration(seconds: 1),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        try {
                          await repository.refreshAll();
                          if (!context.mounted) return;
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Datos actualizados (${repository.orders.length} pedidos)',
                                ),
                                duration: const Duration(seconds: 2),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                        } catch (e) {
                          if (!context.mounted) return;
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text('Error al actualizar: $e'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                        }
                      },
                icon: repository.isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            PopupMenuButton<String>(
              tooltip: 'Cuenta',
              onSelected: (value) {
                if (value == 'logout') unawaited(repository.logout());
              },
              itemBuilder: (context) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        repository.currentUser?.name ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      Text(
                        repository.currentUser?.email ?? '',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF78716C),
                        ),
                      ),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'logout',
                  child: Row(
                    children: [
                      Icon(Icons.logout_rounded, size: 18),
                      SizedBox(width: 8),
                      Text('Cerrar sesión'),
                    ],
                  ),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: AppTheme.brand.withValues(alpha: 0.14),
                  child: Text(
                    repository.currentUser?.initials ?? '?',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.brandDark,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(34),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  ConnectivityBadge(
                    online: repository.isOnline,
                    syncing: repository.isSyncing,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      repository.pendingSyncCount > 0
                          ? '${repository.pendingSyncCount} pedido(s) por sincronizar'
                          : 'Última sincronización: ${repository.lastSync == null ? 'nunca' : formatDateTime(repository.lastSync!)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: repository.pendingSyncCount > 0
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: repository.pendingSyncCount > 0
                            ? AppTheme.warning
                            : const Color(0xFFA8A29E),
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (repository.pendingSyncCount > 0)
                    InkWell(
                      onTap: repository.isOnline
                          ? repository.syncPendingOrders
                          : null,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Text(
                          'Sincronizar',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.brandDark,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            if (repository.optionalUpdateAvailable)
              MaterialBanner(
                backgroundColor: const Color(0xFFFFF7ED),
                content: Text(repository.updateMessage.isNotEmpty ? repository.updateMessage : 'Hay una nueva versión disponible.'),
                leading: const Icon(Icons.system_update_alt_rounded, color: Color(0xFFEA580C)),
                actions: [
                  TextButton(
                    onPressed: () => unawaited(repository.dismissOptionalUpdate()),
                    child: const Text('Después'),
                  ),
                  TextButton(
                    onPressed: () {
                      final url = repository.updateDownloadUrl.trim();
                      if (url.isNotEmpty) {
                        unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication));
                      }
                    },
                    child: const Text('Actualizar'),
                  ),
                ],
              ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: IndexedStack(
                    index: index,
                    children: destinations.map((item) => item.builder()).toList(),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: navIndex < 0 ? 0 : navIndex,
          onDestinationSelected: (value) => setState(() {
            _index = destinations.indexOf(navDestinations[value]);
            // Al entrar desde la barra inferior se usa el filtro por defecto.
            _ordersFilter = 'toCollect';
          }),
          destinations: navDestinations
              .map(
                (item) => NavigationDestination(
                  icon: Icon(item.icon),
                  selectedIcon: Icon(item.selectedIcon),
                  label: item.label,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _Destination {
  const _Destination({
    required this.tab,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.builder,
  });

  final AppTab tab;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() builder;
}
