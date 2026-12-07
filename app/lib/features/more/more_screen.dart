import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/role.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../inventory_losses/inventory_losses_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../subscription/subscription_screen.dart';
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

    final tiles = <Widget>[
      _MenuTile(
        icon: Icons.bar_chart_rounded,
        label: 'Reportes de ventas',
        subtitle: 'Ventas, ticket promedio y productos top',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const ReportsScreen(showAppBar: true),
          ),
        ),
      ),
      _MenuTile(
        icon: Icons.settings_outlined,
        label: 'Configuración',
        subtitle: 'Restaurante, entrega, apariencia y avisos',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
        ),
      ),
      if (role == UserRole.admin) ...[
        if (repository.hasInventoryFeature)
          _MenuTile(
            icon: Icons.report_problem_outlined,
            label: 'Pérdidas de inventario',
            subtitle:
                '${repository.inventoryLosses.length} registro(s) · '
                '${repository.pendingInventoryLosses.length} pendiente(s)',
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
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const UsersScreen()),
          ),
        ),
      ],
      _MenuTile(
        icon: Icons.workspace_premium_outlined,
        label: 'Suscripción',
        subtitle: 'Plan, estado y contacto de soporte',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SubscriptionScreen()),
        ),
      ),
      _MenuTile(
        icon: Icons.logout_rounded,
        label: 'Cerrar sesión',
        subtitle: 'Volver a la pantalla de acceso',
        danger: true,
        onTap: () => unawaited(repository.logout()),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final columns = constraints.maxWidth >= 1200 ? 3 : 2;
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
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: HelpHint(
                'Esta pantalla agrupa las herramientas de administración: '
                'reportes, configuración, pérdidas, usuarios y acceso a la web. '
                'Úsala para administrar el restaurante guardando cada sección. '
                'Tip: la última sincronización se ve arriba.',
              ),
            ),
            const SizedBox(height: 12),
            if (wide)
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 86,
                ),
                itemCount: tiles.length,
                itemBuilder: (context, index) => tiles[index],
              )
            else
              ...tiles,
          ],
        );
      },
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
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;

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
