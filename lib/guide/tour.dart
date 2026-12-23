import 'package:flutter/material.dart';
import 'package:piggybank/budgets/monthly-budget-card.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// One stop of the tour. [finds] picks the widget to light up; without it the
/// text stands alone.
class _Stop {
  const _Stop(this.sticker, this.title, this.text, [this.finds]);

  final String sticker, title, text;
  final bool Function(Widget widget)? finds;
}

bool Function(Widget) _marked(String identifier) =>
    (widget) =>
        widget is Semantics &&
        (widget.properties.identifier == identifier ||
            widget.properties.identifier == '$identifier-selected');

List<_Stop> _stops() => [
  _Stop(
    'smile',
    'Welcome to Astra Ledger'.i18n,
    'See where everything is, in less than a minute.'.i18n,
  ),
  _Stop(
    'pencil',
    'Add a new record'.i18n,
    'Tap here whenever you spend or receive money. An amount and a category are enough.'
        .i18n,
    _marked('add-record'),
  ),
  _Stop(
    'jar',
    'Monthly budget'.i18n,
    'What you can still spend this month. Tap the card to set the amount.'.i18n,
    (widget) => widget is MonthlyBudgetCard,
  ),
  _Stop(
    'clock',
    'Choose a month'.i18n,
    'Tap here to see another month or a whole year.'.i18n,
    _marked('date-text'),
  ),
  _Stop(
    'sun',
    'Calendar'.i18n,
    'What you spent on each day.'.i18n,
    _marked('calendar-tab'),
  ),
  _Stop(
    'chart',
    'Insights'.i18n,
    'Where the money goes, and whether it is more or less than before.'.i18n,
    _marked('insights-tab'),
  ),
  _Stop(
    'bank',
    'Finance'.i18n,
    'Savings, funds, wishes, milestones and stocks.'.i18n,
    _marked('finance-tab'),
  ),
  _Stop(
    'key',
    'Settings'.i18n,
    'Appearance, backup and import. The tutorial for every feature is here too.'
        .i18n,
    _marked('settings-button'),
  ),
];

/// Points at the main controls of the page inside [page], one after another.
/// Returns true when the user wants to read about every feature.
Future<bool> showTour(BuildContext page) async =>
    await Navigator.of(page, rootNavigator: true).push<bool>(
      PageRouteBuilder(
        opaque: false,
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (_, __, ___) => _Tour(page),
      ),
    ) ??
    false;

class _Tour extends StatefulWidget {
  const _Tour(this.page);

  /// Root of the widgets the tour points at.
  final BuildContext page;

  @override
  State<_Tour> createState() => _TourState();
}

class _TourState extends State<_Tour> with WidgetsBindingObserver {
  int _index = 0;
  Rect? _spot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A rotated or resized page has moved; measure once it is laid out again.
  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _spot = _locate(_stops()[_index]));
    });
  }

  /// Where the widget of [stop] is on screen, or null when it is not shown.
  Rect? _locate(_Stop stop) {
    final finds = stop.finds;
    if (finds == null || !widget.page.mounted) return null;
    RenderBox? box;
    void visit(Element element) {
      if (box != null) return;
      final candidate = finds(element.widget) ? element.renderObject : null;
      if (candidate is RenderBox && candidate.attached && candidate.hasSize) {
        box = candidate;
        return;
      }
      element.visitChildren(visit);
    }

    (widget.page as Element).visitChildren(visit);
    final found = box;
    if (found == null || found.size.isEmpty) return null;
    final rect = found.localToGlobal(Offset.zero) & found.size;
    return (Offset.zero & MediaQuery.sizeOf(context)).overlaps(rect)
        ? rect
        : null;
  }

  /// Goes to the next stop that has something to point at.
  void _next() {
    final stops = _stops();
    for (var i = _index + 1; i < stops.length; i++) {
      final spot = _locate(stops[i]);
      if (spot == null) continue;
      setState(() {
        _index = i;
        _spot = spot;
      });
      return;
    }
    Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final stops = _stops();
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final spot = _spot?.inflate(6).intersect((Offset.zero & size).deflate(4));
    // The text goes to the larger side of what it describes.
    final below = spot != null && spot.center.dy < size.height / 2;
    // Without enough room next to it (large text, landscape) the text covers a
    // part of it instead of being squeezed.
    final beside =
        spot != null &&
        (below
                ? size.height - spot.bottom - safe.bottom
                : spot.top - safe.top) >
            170;
    final card = _card(
      context,
      stops[_index],
      last: _index == stops.length - 1,
    );
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _next,
            child: TweenAnimationBuilder<Rect?>(
              tween: RectTween(
                end:
                    spot ??
                    Rect.fromCenter(
                      center: size.center(Offset.zero),
                      width: 0,
                      height: 0,
                    ),
              ),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              builder: (_, rect, __) => CustomPaint(painter: _Shade(rect)),
            ),
          ),
        ),
        Positioned(
          left: safe.left + 16,
          right: safe.right + 16,
          top: beside && below ? spot.bottom + 14 : safe.top + 12,
          bottom: !beside || below
              ? safe.bottom + 12
              : size.height - spot.top + 14,
          child: Align(
            alignment: spot == null
                ? Alignment.center
                : below == beside
                ? Alignment.topCenter
                : Alignment.bottomCenter,
            child: card,
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, _Stop stop, {required bool last}) {
    final colors = AstraColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Material(
        color: colors.card,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StickerImage(
                      asset: StickerCatalog.assetFor(stop.sticker),
                      size: 46,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stop.title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            stop.text,
                            style: const TextStyle(fontSize: 15.5, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, last),
                      child: Text(
                        last ? 'See every feature'.i18n : 'Skip'.i18n,
                      ),
                    ),
                    FilledButton(
                      onPressed: _next,
                      child: Text(last ? 'Done'.i18n : 'Next'.i18n),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Darkens the page except for [spot].
class _Shade extends CustomPainter {
  const _Shade(this.spot);

  final Rect? spot;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(
      spot ?? Rect.zero,
      const Radius.circular(18),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(hole),
      Paint()..color = const Color(0xB3101018),
    );
    if (hole.width < 1) return;
    canvas.drawRRect(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = const Color(0xE6FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_Shade old) => old.spot != spot;
}
