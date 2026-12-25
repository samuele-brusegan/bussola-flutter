import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Green gradient header with the diagonal bottom edge, matching
/// `.header-green` in the web app.
class AppHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool showBack;
  final bool compact;
  final List<Widget>? actions;
  final String? brand;
  final Widget? search;

  const AppHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack = false,
    this.compact = false,
    this.actions,
    this.brand,
    this.search,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final top = MediaQuery.of(context).padding.top;
    final cut = (MediaQuery.sizeOf(context).width * .05).clamp(24.0, 46.0);
    return ClipPath(
      clipper: _DiagonalClipper(cut: cut),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: const Alignment(-1, -.4),
            end: const Alignment(1, .4),
            colors: dark
                ? const [Color(0xff00563b), Color(0xff006e49)]
                : const [Color(0xff006644), Color(0xff008354)],
          ),
        ),
        padding: EdgeInsets.only(
          top: top + 14,
          left: search == null
              ? 16
              : ((MediaQuery.sizeOf(context).width - 760) / 2).clamp(
                  16.0,
                  double.infinity,
                ),
          right: search == null
              ? 16
              : ((MediaQuery.sizeOf(context).width - 760) / 2).clamp(
                  16.0,
                  double.infinity,
                ),
          bottom: cut + (compact ? 12 : 18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (showBack)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _CircleBackButton(
                      onTap: () => Navigator.maybePop(context),
                    ),
                  ),
                if (brand == null && !showBack)
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.9,
                      ),
                    ),
                  )
                else if (brand != null && !showBack)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        brand!,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: search == null ? 15 : 29,
                          letterSpacing: -.8,
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                ...?actions,
              ],
            ),
            if (showBack || brand != null) ...[
              SizedBox(
                height: search != null
                    ? 10
                    : showBack
                    ? 12
                    : 18,
              ),
              search ??
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 28,
                      height: 1.08,
                      letterSpacing: -0.8,
                    ),
                  ),
            ],
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CircleBackButton extends StatelessWidget {
  final VoidCallback onTap;
  const _CircleBackButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: const SizedBox(
          width: 44,
          height: 44,
          child: Icon(Icons.arrow_back, color: Colors.white),
        ),
      ),
    );
  }
}

/// Toggle button for light/dark theme, matching `.theme-button`.
class ThemeToggleButton extends StatelessWidget {
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  const ThemeToggleButton({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final darkActive =
        mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => onChanged(darkActive ? ThemeMode.light : ThemeMode.dark),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            darkActive ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _DiagonalClipper extends CustomClipper<Path> {
  final double cut;
  const _DiagonalClipper({required this.cut});

  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height)
    ..lineTo(size.width, size.height - cut)
    ..lineTo(size.width, 0)
    ..close();

  @override
  bool shouldReclip(_DiagonalClipper old) => old.cut != cut;
}
