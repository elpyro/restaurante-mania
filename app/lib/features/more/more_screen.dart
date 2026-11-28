import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/role.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../appearance/appearance_screen.dart';
import '../inventory_losses/inventory_losses_screen.dart';
import '../notifications/notifications_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../users/users_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<RestaurantRepository>();
    final role = repository.role ?? UserRole.admin;
    final user = repository.currentUser;

    // `AppShell` ya muestra esta pestaña solo a administradores. La guardia
    // evita exponerla si en el futuro se agrega a otro rol por error.
    if (role != UserRole.admin) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: const [
          EmptyState(
            icon: Icons.lock_outline_rounded,
            title: 'Solo administradores',
            message:
                'Esta sección está disponible únicamente para administradores.',
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppTheme.brand, AppTheme.brandDark],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white.withValues(alpha: 0.2),
                child: Text(
                  user?.initials ?? '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.name ?? '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${role.label} · ${user?.email ?? ''}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEDEAE6)),
          ),
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  repository.isOnline
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_off_rounded,
                  color:
                      repository.isOnline ? AppTheme.success : AppTheme.warning,
                ),
                title: Text(
                  repository.isOnline ? 'En línea' : 'Sin conexión',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  repository.pendingSyncCount > 0
                      ? '${repository.pendingSyncCount} pedido(s) por sincronizar'
                      : 'Todos los pedidos están sincronizados',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: repository.isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        tooltip: 'Sincronizar',
                        onPressed: repository.isOnline &&
                                !repository.isSyncing
                            ? repository.syncPendingOrders
                            : null,
                        icon: const Icon(Icons.sync_rounded),
                      ),
              ),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: const Icon(Icons.schedule_rounded, size: 20),
                title: const Text(
                  'Última sincronización',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  repository.lastSync == null
                      ? 'Nunca'
                      : formatDateTime(repository.lastSync!),
                  style: const TextStyle(fontSize: 10.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: HelpHint(
            'Espacio de administradores. Al agregar ingredientes a la receta '
            'de un plato, el stock se descuenta del inventario al preparar '
            'los pedidos.',
          ),
        ),
        const SizedBox(height: 12),
        _MenuTile(
          icon: Icons.bar_chart_rounded,
          label: 'Reportes de ventas',
          subtitle: 'Ventas, ticket promedio y productos top',
          helpText: 'Consulta las ventas del turno o de un rango de fechas.',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ReportsScreen(showAppBar: true),
            ),
          ),
        ),
        _MenuTile(
          icon: Icons.settings_outlined,
          label: 'Configuración',
          subtitle: 'Restaurante, conexión y datos demo',
          helpText: 'Cambia los datos del restaurante y la conexión con la web.',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
          ),
        ),
        _MenuTile(
          icon: Icons.notifications_none_rounded,
          label: 'Notificaciones',
          subtitle: repository.notificationPreferences.silentAll
              ? 'Todos los avisos silenciados'
              : 'Push, tono e importancia por categoría',
          helpText: 'Ajusta los avisos de pedidos, stock y cierre de turno.',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const NotificationsScreen(),
            ),
          ),
        ),
        _MenuTile(
          icon: Icons.palette_outlined,
          label: 'Apariencia',
          subtitle: 'Colores y textos de la web pública',
          helpText: 'Personaliza cómo se ve el restaurante en la web.',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const AppearanceScreen(),
            ),
          ),
        ),
        if (role == UserRole.admin) ...[
          _MenuTile(
            icon: Icons.report_problem_outlined,
            label: 'Pérdidas de inventario',
            subtitle:
                '${repository.inventoryLosses.length} registro(s) · '
                '${repository.pendingInventoryLosses.length} pendiente(s)',
            helpText: 'Registra mermas y caducidades con foto y auditoría.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const InventoryLossesScreen(),
              ),
            ),
          ),
          _MenuTile(
            icon: Icons.manage_accounts_outlined,
            label: 'Usuarios',
            subtitle:
                '${repository.users.length} cuentas · alta, edición y roles',
            helpText: 'Crea usuarios y asigna roles de administrador, caja, mesero o cocina.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const UsersScreen()),
            ),
          ),
        ],
        _MenuTile(
          icon: Icons.logout_rounded,
          label: 'Cerrar sesión',
          subtitle: 'Volver a la pantalla de acceso',
          danger: true,
          helpText: 'Sale de la cuenta actual de este dispositivo.',
          onTap: () => unawaited(repository.logout()),
        ),
      ],
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
    this.helpText,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;
  final String? helpText;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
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
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (danger ? AppTheme.danger : AppTheme.brand)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 19,
                    color: danger ? AppTheme.danger : AppTheme.brandDark,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: danger ? AppTheme.danger : AppTheme.ink,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF78716C),
                        ),
                      ),
                    ],
                  ),
                ),
                if (helpText != null)
                  Tooltip(
                    message: helpText!,
                    child: const Icon(
                      Icons.help_outline_rounded,
                      size: 16,
                      color: Color(0xFFA8A29E),
                    ),
                  ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFFA8A29E),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
