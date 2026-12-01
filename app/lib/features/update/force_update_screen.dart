import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';

class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({
    super.key,
    required this.message,
    required this.downloadUrl,
    required this.latestVersion,
  });

  final String message;
  final String downloadUrl;
  final String latestVersion;

  Future<void> _openDownload(BuildContext context) async {
    final url = downloadUrl.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay enlace de descarga configurado. Contacta a soporte.')),
      );
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir el enlace de descarga.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppTheme.brand.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.system_update_rounded, size: 52, color: AppTheme.brandDark),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Actualización requerida',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.ink),
                  ),
                  if (latestVersion.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('Versión disponible: $latestVersion', style: const TextStyle(fontSize: 13, color: Color(0xFF78716C))),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    message.trim().isNotEmpty ? message : 'Esta versión ya no es compatible. Actualiza para continuar.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFF57534E)),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _openDownload(context),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Descargar actualización'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
