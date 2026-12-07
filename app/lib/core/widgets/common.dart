import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'file_image_stub.dart' if (dart.library.io) 'file_image_io.dart' as file_image;

/// Una línea «N etiqueta» con el número en negrita y coloreado.
class StatCardLine {
  const StatCardLine(this.value, this.label, {this.color = AppTheme.ink});

  final String value;
  final String label;
  final Color color;
}

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    this.value,
    required this.icon,
    this.accent = AppTheme.brand,
    this.subtitle,
    this.lines = const <StatCardLine>[],
    this.subtitleMaxLines = 1,
    this.onTap,
  });

  final String label;

  /// Número grande opcional. Las fichas con varios conteos usan [lines].
  final String? value;
  final IconData icon;
  final Color accent;
  final String? subtitle;

  /// Conteos destacados, uno por línea (por ejemplo «4 registrados»).
  final List<StatCardLine> lines;

  /// Líneas permitidas en el subtítulo de texto plano.
  final int subtitleMaxLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEAE6)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A1C1917),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF78716C),
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          if (value != null && value!.isNotEmpty) ...[
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value!,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ],
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final line in lines) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    line.value,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: line.color,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      line.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: Color(0xFF78716C),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
            ],
          ],
          if (subtitle != null && lines.isEmpty) ...[
            SizedBox(height: value == null || value!.isEmpty ? 10 : 2),
            Text(
              subtitle!,
              maxLines: subtitleMaxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                height: 1.2,
                color: Color(0xFF78716C),
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return card;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: card,
    );
  }
}

/// Espacio inferior que debe reservar cualquier bottom sheet: teclado más
/// barra de navegación/gesture bar del dispositivo.
double sheetBottomInset(BuildContext context) {
  final media = MediaQuery.of(context);
  return media.viewInsets.bottom + media.viewPadding.bottom;
}

/// Contenido de un bottom sheet que se puede desplazar y que se eleva mientras
/// el teclado está abierto, para que el último botón nunca quede oculto.
class SheetContent extends StatelessWidget {
  const SheetContent({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 12, 18, 20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final bottomInset = sheetBottomInset(context);
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: bottomInset),
      duration: const Duration(milliseconds: 120),
      curve: Curves.decelerate,
      child: SingleChildScrollView(
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Texto de ayuda de una línea, con icono y semántica para lectores de pantalla.
class HelpHint extends StatelessWidget {
  const HelpHint(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: text,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.help_outline_rounded,
              size: 13,
              color: Color(0xFFA8A29E),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style:
                  style ??
                  const TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF78716C),
                    height: 1.35,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.action,
    this.padding = const EdgeInsets.only(top: 20, bottom: 10),
  });

  final String title;
  final Widget? action;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 42, color: const Color(0xFFA8A29E)),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF78716C),
                height: 1.4,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class ConnectivityBadge extends StatelessWidget {
  const ConnectivityBadge({
    super.key,
    required this.online,
    required this.syncing,
  });

  final bool online;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    final color = syncing
        ? AppTheme.brand
        : online
        ? AppTheme.success
        : AppTheme.danger;
    final label = syncing
        ? 'Sincronizando'
        : online
        ? 'En línea'
        : 'Sin conexión';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (syncing)
            SizedBox(
              width: 9,
              height: 9,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: color),
            )
          else
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class MenuItemImage extends StatelessWidget {
  const MenuItemImage({
    super.key,
    required this.imageUrl,
    required this.emoji,
    this.size = 44,
    this.borderRadius = 12,
    this.emojiFontSize,
  });

  final String imageUrl;
  final String emoji;
  final double size;
  final double borderRadius;
  final double? emojiFontSize;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl.trim();
    final emojiStyle = TextStyle(fontSize: emojiFontSize ?? size * 0.52);
    Widget fallback() => Center(child: Text(emoji, style: emojiStyle));

    final content = url.isEmpty
        ? fallback()
        : (url.startsWith('http://') || url.startsWith('https://'))
        ? (kIsWeb
            ? Image.network(
                url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback(),
              )
            : CachedNetworkImage(
                imageUrl: url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => fallback(),
              ))
        : file_image.fileImage(
            url,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback(),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFFFFF7ED),
        child: content,
      ),
    );
  }
}
