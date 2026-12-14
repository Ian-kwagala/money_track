import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';

/// Visual tokens for the Analytics and Saving Plans screens.
///
/// In dark mode this matches the deep obsidian cards, neon-lime (`#B7F44A`),
/// and soft periwinkle-lavender (`#B6BBFF`) accents from the reference design.
/// In light mode it keeps the same accent language on crisp light surfaces so
/// the app's theme toggle works cleanly everywhere.
class AnalyticsPalette {
  final bool isDark;
  final Color bg;
  final Color card;
  final Color cardElevated;
  final Color border;
  final Color lime;
  final Color limeInk;
  final Color lavender;
  final Color lavenderDeep;
  final Color lavenderInk;
  final Color coral;
  final Color amber;
  final Color textPrimary;
  final Color textSecondary;

  const AnalyticsPalette({
    required this.isDark,
    required this.bg,
    required this.card,
    required this.cardElevated,
    required this.border,
    required this.lime,
    required this.limeInk,
    required this.lavender,
    required this.lavenderDeep,
    required this.lavenderInk,
    required this.coral,
    required this.amber,
    required this.textPrimary,
    required this.textSecondary,
  });

  /// Resolves the palette from the current theme brightness.
  factory AnalyticsPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const AnalyticsPalette(
        isDark: true,
        bg: Color(0xFF0A0C0E),
        card: Color(0xFF14171C),
        cardElevated: Color(0xFF1D2229),
        border: Color(0xFF262B33),
        lime: Color(0xFFB7F44A),
        limeInk: Color(0xFF0E1405),
        lavender: Color(0xFFB6BBFF),
        lavenderDeep: Color(0xFF9399FF),
        lavenderInk: Color(0xFF111322),
        coral: Color(0xFFFF7268),
        amber: Color(0xFFF6E665),
        textPrimary: Color(0xFFF8FAFC),
        textSecondary: Color(0xFF8C949E),
      );
    }

    final c = context.colors;
    return AnalyticsPalette(
      isDark: false,
      bg: c.bg,
      card: Colors.white,
      cardElevated: const Color(0xFFF1F5F3),
      border: c.border,
      lime: const Color(0xFFB7F44A),
      limeInk: const Color(0xFF111807),
      lavender: const Color(0xFFB6BBFF),
      lavenderDeep: const Color(0xFF8C92FA),
      lavenderInk: const Color(0xFF111322),
      coral: const Color(0xFFEF5350),
      amber: const Color(0xFFF59E0B),
      textPrimary: c.textPrimary,
      textSecondary: c.mutedForeground,
    );
  }

  /// Rotating accent palette used for multi-segment rings (like Saving Plans).
  List<Color> get ringPalette => [
        lime,
        lavender,
        amber,
        coral,
        const Color(0xFF5EEAD4),
        const Color(0xFFF472B6),
      ];
}

/// Displays a currency amount that counts smoothly in real time from zero up
/// to [target] whenever [motionKey] changes (or on first build).
///
/// The whole-number portion uses [style] and the fractional digits (e.g. `.00`)
/// use a slightly smaller, softer [decimalStyle] to match the reference design.
class CountingMoneyText extends StatefulWidget {
  final double target;
  final String symbol;
  final int motionKey;
  final TextStyle style;
  final TextStyle? decimalStyle;
  final bool showDecimals;
  final bool signed;
  final String prefix;
  final Duration duration;

  const CountingMoneyText({
    super.key,
    required this.target,
    required this.symbol,
    required this.motionKey,
    required this.style,
    this.decimalStyle,
    this.showDecimals = true,
    this.signed = false,
    this.prefix = '',
    this.duration = const Duration(milliseconds: 900),
  });

  @override
  State<CountingMoneyText> createState() => _CountingMoneyTextState();
}

class _CountingMoneyTextState extends State<CountingMoneyText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _animation;
  double _from = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _setupAnimation(from: 0, to: widget.target);
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant CountingMoneyText oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Restart from 0 when the user clicks onto the page or switches filter tabs
    // so the live counting "loading" feel replays cleanly.
    if (widget.motionKey != oldWidget.motionKey) {
      _setupAnimation(from: 0, to: widget.target);
      _controller.forward(from: 0);
    } else if (widget.target != oldWidget.target) {
      _setupAnimation(from: _animation.value, to: widget.target);
      _controller.forward(from: 0);
    }
  }

  void _setupAnimation({required double from, required double to}) {
    _from = from;
    _animation = Tween<double>(begin: _from, end: to).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        final value = _animation.value;
        final signPrefix = widget.signed && value < 0 ? '-' : widget.prefix;
        final absVal = value.abs();

        // Format integer part with thousand separators and keep two decimal digits
        // separately so the `.00` tail can render smaller and softer.
        final fixed = absVal.toStringAsFixed(2);
        final dotIdx = fixed.indexOf('.');
        final wholeNum = int.tryParse(fixed.substring(0, dotIdx)) ?? 0;
        final decimalPart = fixed.substring(dotIdx); // e.g. ".00"
        final formattedWhole = NumberFormat('#,##0').format(wholeNum);

        final effectiveDecimalStyle = widget.decimalStyle ??
            widget.style.copyWith(
              fontSize: (widget.style.fontSize ?? 24) * 0.56,
              fontWeight: FontWeight.w600,
              color: (widget.style.color ?? Colors.white).withValues(alpha: 0.58),
            );

        return Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$signPrefix${widget.symbol} $formattedWhole', style: widget.style),
              if (widget.showDecimals)
                TextSpan(text: decimalPart, style: effectiveDecimalStyle),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// Counts a numeric value (such as a percentage) from 0 to [target] in real time.
class CountingPercentText extends StatefulWidget {
  final double target;
  final int motionKey;
  final int decimals;
  final String prefix;
  final String suffix;
  final TextStyle style;
  final Duration duration;

  const CountingPercentText({
    super.key,
    required this.target,
    required this.motionKey,
    this.decimals = 1,
    this.prefix = '',
    this.suffix = '%',
    required this.style,
    this.duration = const Duration(milliseconds: 850),
  });

  @override
  State<CountingPercentText> createState() => _CountingPercentTextState();
}

class _CountingPercentTextState extends State<CountingPercentText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _animation = Tween<double>(begin: 0, end: widget.target).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant CountingPercentText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motionKey != oldWidget.motionKey) {
      _animation = Tween<double>(begin: 0, end: widget.target).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
      );
      _controller.forward(from: 0);
    } else if (widget.target != oldWidget.target) {
      _animation = Tween<double>(begin: _animation.value, end: widget.target).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
      );
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        final text = widget.decimals == 0
            ? _animation.value.round().toString()
            : _animation.value.toStringAsFixed(widget.decimals);
        return Text('${widget.prefix}$text${widget.suffix}', style: widget.style);
      },
    );
  }
}

/// Sleek top bar used on Analytics and Saving Plans: circular back button on the
/// left (when pushed as a route), centered title, and circular `...` options
/// button on the right.
class AnalyticsTopBar extends StatelessWidget {
  final String title;
  final bool showBack;
  final VoidCallback? onReplay;
  final VoidCallback? onToggleTheme;
  final bool isDarkMode;
  final VoidCallback? onViewTransactions;

  const AnalyticsTopBar({
    super.key,
    required this.title,
    this.showBack = false,
    this.onReplay,
    this.onToggleTheme,
    required this.isDarkMode,
    this.onViewTransactions,
  });

  @override
  Widget build(BuildContext context) {
    final p = AnalyticsPalette.of(context);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: showBack
                  ? _CircleActionButton(
                      palette: p,
                      icon: Icons.chevron_left_rounded,
                      tooltip: 'Back',
                      onTap: () => Navigator.maybePop(context),
                    )
                  : _CircleActionButton(
                      palette: p,
                      icon: Icons.refresh_rounded,
                      tooltip: 'Replay live count',
                      onTap: onReplay,
                    ),
            ),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: p.textPrimary,
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Options',
              color: p.cardElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: p.border),
              ),
              onSelected: (value) {
                switch (value) {
                  case 'replay':
                    onReplay?.call();
                    break;
                  case 'theme':
                    onToggleTheme?.call();
                    break;
                  case 'tx':
                    onViewTransactions?.call();
                    break;
                }
              },
              itemBuilder: (ctx) => [
                if (onReplay != null)
                  PopupMenuItem(
                    value: 'replay',
                    child: Row(
                      children: [
                        Icon(Icons.play_circle_outline_rounded, size: 18, color: p.lime),
                        const SizedBox(width: 10),
                        Text('Replay motion', style: TextStyle(color: p.textPrimary, fontSize: 13)),
                      ],
                    ),
                  ),
                if (onToggleTheme != null)
                  PopupMenuItem(
                    value: 'theme',
                    child: Row(
                      children: [
                        Icon(
                          isDarkMode ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
                          size: 18,
                          color: p.lavender,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          isDarkMode ? 'Switch to Light mode' : 'Switch to Dark mode',
                          style: TextStyle(color: p.textPrimary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                if (onViewTransactions != null)
                  PopupMenuItem(
                    value: 'tx',
                    child: Row(
                      children: [
                        Icon(Icons.receipt_long_outlined, size: 18, color: p.textSecondary),
                        const SizedBox(width: 10),
                        Text('All transactions', style: TextStyle(color: p.textPrimary, fontSize: 13)),
                      ],
                    ),
                  ),
              ],
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: p.cardElevated,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.border),
                ),
                child: Icon(Icons.more_horiz_rounded, color: p.textPrimary, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final AnalyticsPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _CircleActionButton({
    required this.palette,
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.cardElevated,
        shape: CircleBorder(side: BorderSide(color: palette.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: palette.textPrimary, size: 20),
          ),
        ),
      ),
    );
  }
}
