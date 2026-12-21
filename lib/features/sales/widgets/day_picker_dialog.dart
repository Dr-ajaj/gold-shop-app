/// Our own day-picker dialog: the Material 3 date picker shell (header,
/// edit/calendar toggle, divider, OK/cancel) around the stock
/// [CalendarDatePicker], so it looks exactly like `showDatePicker` with the
/// app theme — plus optional thin rings on days that have sales.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:material_ui/material_ui.dart';

/// Loads the per-day counts (`yyyy-mm-dd` → count) of a month `yyyy-mm`.
typedef MonthCountsLoader = Future<Map<String, int>> Function(String ym);

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _ym(DateTime d) => _iso(d).substring(0, 7);

/// Shows [DayPickerDialog] (Arabic) → the picked day, or null when cancelled.
Future<DateTime?> showDayPicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  Map<String, int>? dayCounts,
  MonthCountsLoader? loadMonthCounts,
}) {
  final Widget dialog = Localizations.override(
    context: context,
    locale: const Locale('ar'),
    child: DayPickerDialog(
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      dayCounts: dayCounts,
      loadMonthCounts: loadMonthCounts,
    ),
  );
  return showDialog<DateTime>(context: context, builder: (_) => dialog);
}

/// Material 3 date-picker dialog (same sizes, header, divider and actions as
/// [DatePickerDialog]) with an optional sales ring on each day.
class DayPickerDialog extends StatefulWidget {
  DayPickerDialog({
    super.key,
    required DateTime initialDate,
    required DateTime firstDate,
    required DateTime lastDate,
    this.dayCounts,
    this.loadMonthCounts,
  }) : initialDate = DateUtils.dateOnly(initialDate),
       firstDate = DateUtils.dateOnly(firstDate),
       lastDate = DateUtils.dateOnly(lastDate);

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  /// `yyyy-mm-dd` → number of sales; null = no rings at all.
  final Map<String, int>? dayCounts;

  /// Called when the shown month changes to a month not loaded yet.
  final MonthCountsLoader? loadMonthCounts;

  @override
  State<DayPickerDialog> createState() => _DayPickerDialogState();
}

class _DayPickerDialogState extends State<DayPickerDialog> {
  static const _calendarPortraitSize = Size(360.0, 568.0);
  static const _calendarLandscapeSize = Size(496.0, 346.0);
  static const _inputPortraitSize = Size(328.0, 270.0);
  static const _inputLandscapeSize = Size(496, 160.0);

  late DateTime _selected = widget.initialDate;
  bool _input = false;
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _formKey = GlobalKey<FormState>();
  final _calendarKey = GlobalKey();

  late final Map<String, int>? _counts = widget.dayCounts == null ? null : {...widget.dayCounts!};
  late final Set<String> _loaded = {_ym(widget.initialDate)};

  bool get _rings => _counts != null;

  Future<void> _onMonth(DateTime month) async {
    final ym = _ym(month);
    final load = widget.loadMonthCounts;
    if (!_rings || load == null || !_loaded.add(ym)) return;
    try {
      final m = await load(ym);
      if (!mounted) return;
      setState(() {
        _counts!.removeWhere((k, _) => k.startsWith(ym));
        _counts.addAll(m);
      });
    } catch (_) {
      _loaded.remove(ym); // try again next time the month is shown
    }
  }

  void _ok() {
    if (_input) {
      final form = _formKey.currentState!;
      if (!form.validate()) {
        setState(() => _autovalidate = AutovalidateMode.always);
        return;
      }
      form.save();
    }
    Navigator.pop(context, _selected);
  }

  void _toggleMode() => setState(() {
    if (_input) {
      _formKey.currentState!.save();
    } else {
      _autovalidate = AutovalidateMode.disabled;
    }
    _input = !_input;
  });

  Widget _day(BuildContext context, CalendarDatePickerDayDetails d) {
    final counts = _counts!;
    final n = counts[_iso(d.day)] ?? 0;
    if (n <= 0) return d.child;
    final ym = _ym(d.day);
    var max = 0;
    counts.forEach((k, v) {
      if (v > max && k.startsWith(ym)) max = v;
    });
    final ratio = (n / max).clamp(0.0, 1.0);
    return CustomPaint(
      foregroundPainter: SalesRingPainter(color: Theme.of(context).colorScheme.primary, ratio: ratio),
      child: d.child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = MaterialLocalizations.of(context);
    final orientation = MediaQuery.orientationOf(context);
    final landscape = orientation == Orientation.landscape;
    final dpTheme = DatePickerTheme.of(context);
    final defaults = DatePickerTheme.defaults(context);

    var headlineStyle = dpTheme.headerHeadlineStyle ?? defaults.headerHeadlineStyle;
    if (_input && landscape) headlineStyle = theme.textTheme.headlineSmall;
    final headerFg = dpTheme.headerForegroundColor ?? defaults.headerForegroundColor;
    headlineStyle = headlineStyle?.copyWith(color: headerFg);

    final actions = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52.0),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: landscape ? 1.6 : 3.0,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OverflowBar(
              spacing: 8,
              children: [
                TextButton(
                  style: dpTheme.cancelButtonStyle ?? defaults.cancelButtonStyle,
                  onPressed: () => Navigator.pop(context),
                  child: Text(l.cancelButtonLabel),
                ),
                TextButton(
                  style: dpTheme.confirmButtonStyle ?? defaults.confirmButtonStyle,
                  onPressed: _ok,
                  child: Text(l.okButtonLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final Widget picker = _input
        ? Form(
            key: _formKey,
            autovalidateMode: _autovalidate,
            child: SizedBox(
              height: landscape ? 108.0 : 98.0,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Shortcuts(
                  shortcuts: const {SingleActivator(LogicalKeyboardKey.enter): NextFocusIntent()},
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 2.0,
                          child: InputDatePickerFormField(
                            initialDate: _selected,
                            firstDate: widget.firstDate,
                            lastDate: widget.lastDate,
                            onDateSubmitted: (d) => setState(() => _selected = d),
                            onDateSaved: (d) => setState(() => _selected = d),
                            autofocus: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : CalendarDatePicker(
            key: _calendarKey,
            initialDate: _selected,
            firstDate: widget.firstDate,
            lastDate: widget.lastDate,
            onDateChanged: (d) => setState(() => _selected = d),
            onDisplayedMonthChanged: _onMonth,
            dayBuilder: _rings ? _day : null,
          );

    final header = _Header(
      helpText: l.datePickerHelpText,
      titleText: l.formatMediumDate(_selected),
      titleStyle: headlineStyle,
      orientation: orientation,
      isShort: landscape,
      entryModeButton: IconButton(
        icon: Icon(_input ? Icons.calendar_today : Icons.edit_outlined),
        color: headerFg,
        tooltip: _input ? l.calendarModeButtonLabel : l.inputDateModeButtonLabel,
        onPressed: _toggleMode,
      ),
    );

    final textScale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 3.0).scale(14.0) / 14.0;
    final size =
        (switch ((_input, landscape)) {
          (false, false) => _calendarPortraitSize,
          (true, false) => _inputPortraitSize,
          (false, true) => _calendarLandscapeSize,
          (true, true) => _inputLandscapeSize,
        }) *
        textScale;

    return Dialog(
      backgroundColor: dpTheme.backgroundColor ?? defaults.backgroundColor,
      elevation: dpTheme.elevation ?? defaults.elevation!,
      shadowColor: dpTheme.shadowColor ?? defaults.shadowColor,
      surfaceTintColor: dpTheme.surfaceTintColor ?? defaults.surfaceTintColor,
      shape: dpTheme.shape ?? defaults.shape,
      clipBehavior: Clip.antiAlias,
      child: AnimatedContainer(
        width: size.width,
        height: size.height,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeIn,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 3.0,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fullyPortrait = constraints.maxHeight >= math.min(size.height, _inputPortraitSize.height);
              if (!landscape) {
                final body = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (fullyPortrait || !_input) header,
                    Divider(height: 0, color: dpTheme.dividerColor),
                    if (fullyPortrait || _input) ...[Expanded(child: picker), actions],
                  ],
                );
                return withCloseX(context, body);
              }
              final body = Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  VerticalDivider(width: 0, color: dpTheme.dividerColor),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [Expanded(child: picker), actions],
                    ),
                  ),
                ],
              );
              if (!isShowcase(context)) return body;
              // Wide: over the coloured header, clear of the month arrows.
              return Stack(
                children: [
                  body,
                  const PositionedDirectional(top: 8, start: 108, child: CloseX()),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Copy of the Material date-picker header (help text + headline + mode button).
class _Header extends StatelessWidget {
  const _Header({
    required this.helpText,
    required this.titleText,
    required this.titleStyle,
    required this.orientation,
    required this.isShort,
    required this.entryModeButton,
  });

  final String helpText;
  final String titleText;
  final TextStyle? titleStyle;
  final Orientation orientation;
  final bool isShort;
  final Widget entryModeButton;

  @override
  Widget build(BuildContext context) {
    final dpTheme = DatePickerTheme.of(context);
    final defaults = DatePickerTheme.defaults(context);
    final bg = dpTheme.headerBackgroundColor ?? defaults.headerBackgroundColor;
    final fg = dpTheme.headerForegroundColor ?? defaults.headerForegroundColor;
    final helpStyle = (dpTheme.headerHelpStyle ?? defaults.headerHelpStyle)?.copyWith(color: fg);
    final scaler = MediaQuery.textScalerOf(context);
    final currentScale = scaler.scale(14.0) / 14.0;
    final maxHeaderScale = math.min(currentScale, 1.4);
    final textScale = scaler.clamp(maxScaleFactor: maxHeaderScale).scale(14.0) / 14.0;
    final scaledFontSize = scaler.scale(titleStyle?.fontSize ?? 32);
    final headerScale = textScale > 1 ? textScale : 1.0;
    final portrait = orientation == Orientation.portrait;

    final help = Text(
      helpText,
      style: helpStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textScaler: scaler.clamp(maxScaleFactor: math.min(textScale, portrait ? 1.6 : 1.4)),
    );
    final title = Text(
      titleText,
      semanticsLabel: titleText,
      style: titleStyle,
      maxLines: portrait ? (scaledFontSize > 70 ? 2 : 1) : (scaledFontSize > 40 ? 3 : 2),
      overflow: TextOverflow.ellipsis,
      textScaler: scaler.clamp(maxScaleFactor: textScale),
    );

    if (portrait) {
      return Semantics(
        container: true,
        child: SizedBox(
          height: 120.0 * (headerScale > 1.3 ? headerScale - 0.2 : 1.0),
          child: Material(
            color: bg,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 24, end: 12, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  help,
                  const Flexible(child: SizedBox(height: 38)),
                  Row(
                    children: [
                      Expanded(child: title),
                      Semantics(container: true, child: entryModeButton),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      child: SizedBox(
        width: 152.0,
        child: Material(
          color: bg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: help),
              SizedBox(height: isShort ? 16 : 56),
              Expanded(
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: title),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8.0, end: 4.0, bottom: 6.0),
                child: Semantics(container: true, child: entryModeButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ~1px arc just outside the day circle: sweep 360°·[ratio] (at least 60°),
/// opacity 0.25 → 1.0 by the same ratio. Starts at the top, clockwise.
class SalesRingPainter extends CustomPainter {
  const SalesRingPainter({required this.color, required this.ratio});

  final Color color;

  /// count / the month's highest count, 0..1.
  final double ratio;

  static const double strokeWidth = 1.0;

  double get sweep => math.max(math.pi / 3, 2 * math.pi * ratio);
  double get opacity => 0.25 + 0.75 * ratio;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    // Day circle = CircleBorder in the cell → diameter min(w, h); ring 1.5px outside it.
    final r = size.shortestSide / 2 + 1.5;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true
      ..color = color.withValues(alpha: color.a * opacity);
    final rect = Rect.fromCircle(center: center, radius: r);
    if (sweep >= 2 * math.pi - 1e-6) {
      canvas.drawCircle(center, r, paint);
    } else {
      canvas.drawArc(rect, -math.pi / 2, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(SalesRingPainter old) => old.color != color || old.ratio != ratio;
}
