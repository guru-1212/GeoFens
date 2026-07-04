import 'dart:ui';

import 'package:flutter/material.dart';

/// A frosted, translucent card — the core surface of the premium employee UI.
///
/// Blurs whatever is behind it (the [AuroraBackground]) and lays a soft
/// tint + hairline border on top. Adapts to light/dark automatically.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.62);
    final border = dark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.white.withValues(alpha: 0.85);
    final r = BorderRadius.circular(radius);
    final content = Padding(padding: padding, child: child);

    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: r,
            border: Border.all(color: border),
          ),
          // A transparent Material gives ListTiles/InkWells inside the card a
          // proper ancestor for ink splashes.
          child: Material(
            type: MaterialType.transparency,
            child: onTap == null
                ? content
                : InkWell(borderRadius: r, onTap: onTap, child: content),
          ),
        ),
      ),
    );
  }
}

/// Soft, brand-tinted gradient backdrop with two blurred color "auroras".
/// Everything premium in the app floats over this.
class AuroraBackground extends StatelessWidget {
  const AuroraBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? const [Color(0xFF0B1223), Color(0xFF070B15)]
                    : const [Color(0xFFEDF1FB), Color(0xFFE4EAF6)],
              ),
            ),
          ),
        ),
        Positioned(
          top: -90,
          right: -70,
          child: _blob(scheme.primary.withValues(alpha: dark ? 0.30 : 0.22), 280),
        ),
        Positioned(
          top: 160,
          left: -90,
          child: _blob(
              const Color(0xFF00C853).withValues(alpha: dark ? 0.16 : 0.14), 260),
        ),
        child,
      ],
    );
  }

  Widget _blob(Color color, double size) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
          ),
        ),
      );
}
