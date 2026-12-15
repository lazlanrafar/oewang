import 'package:decimal/decimal.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_header.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_row.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/core/format/amount_format.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/money.dart';

/// Workspace currencies for the keypad tabs: the main currency (IDR) first,
/// then the workspace sub-currencies.
// shortcut: sub-currencies went with their API, so the tabs stay hidden and
// an amount is entered in its wallet's currency. Foreign-currency entry comes
// back over `/v1/fx/currencies` (FX-2, TXN-21) in M2 (OEW-086).
List<String> workspaceCurrencyCodes(WidgetRef ref) => const ['IDR'];

/// `InputContext.currency` / `InputContext.amount` — a labelled row that opens
/// the keypad drawer and shows the live-grouped amount (always with the ISO
/// code, e.g. "IDR 1.000"). [workspaceTabs] enables the workspace currency
/// switcher in the keypad.
Widget buildCurrencyContext(
  BuildContext context,
  Input widget, {
  required String currency,
  required ValueChanged<String> onCurrencyChange,
  required bool workspaceTabs,
  ValueChanged<Decimal>? onAmountSubmitted,
}) {
  final palette = context.palette;
  final label = widget.label ?? 'Amount';
  void open() => openAmountDrawer(
    context,
    id: widget.drawerId ?? label,
    initial: widget.amount ?? Decimal.zero,
    title: label,
    currency: currency,
    workspaceTabs: workspaceTabs,
    onChanged: widget.onAmountChanged!,
    onCurrencyChanged: onCurrencyChange,
    onSubmitted: onAmountSubmitted,
  );

  // As in Money Manager: blank until typed (the keypad's currency bar names
  // the currency, OEW-121), the keys as typed while the keypad is open
  // ("Rp 5 + 8"), and the amount padded to two places once it closes.
  final controller = FormDrawerScope.maybeOf(context);
  final id = widget.drawerId ?? label;
  Widget valueText() {
    final entry = controller?.activeId == id ? controller?.entry : null;
    final amount = widget.amount ?? Decimal.zero;
    final style = OewangFonts.currency(
      color: widget.valueColor ?? palette.foreground,
      fontSize: OewangFonts.callout,
    );
    if (entry != null) {
      return Text('${AmountFormat.symbolFor(currency)}$entry', style: style);
    }
    if (amount == Decimal.zero) {
      return Text(
        widget.placeholder,
        style: OewangFonts.sans(
          color: palette.mutedForeground,
          fontSize: OewangFonts.callout,
        ),
      );
    }
    return Text(
      Money(amount: amount, currency: currency).format(),
      style: style,
    );
  }

  return inputFieldLayout(
    context,
    widget,
    label: label,
    onTap: open,
    value: controller == null
        ? valueText()
        : ListenableBuilder(
            listenable: controller,
            builder: (_, _) => valueText(),
          ),
  );
}

// ── Keypad drawer ───────────────────────────────────────────────────────────

/// Opens the amount keypad — in the shared panel when a [FormDrawerHost] is an
/// ancestor, otherwise as a modal bottom sheet.
void openAmountDrawer(
  BuildContext context, {
  required String id,
  required Decimal initial,
  required ValueChanged<Decimal> onChanged,
  String title = 'Amount',
  String currency = 'IDR',
  ValueChanged<String>? onCurrencyChanged,
  bool workspaceTabs = false,
  ValueChanged<Decimal>? onSubmitted,
}) {
  final controller = FormDrawerScope.maybeOf(context);
  controller?.open(
    id,
    (_) => AmountKeypad(
      initial: initial,
      title: title,
      currency: currency,
      workspaceTabs: workspaceTabs,
      onChanged: onChanged,
      onCurrencyChanged: onCurrencyChanged,
      onSubmit: (v) {
        // Close first — onSubmitted may open the next field's drawer, and
        // that must win over this stale close().
        controller.close();
        onSubmitted?.call(v);
      },
      onClose: controller.close,
    ),
  );
}

/// A full-bleed numeric keypad (no in-panel display) for entering an amount.
///
/// As the user types, [onChanged] fires live so the value renders in the form
/// field above. [onSubmit] is called with the evaluated value (OK) and
/// [onClose] when the close button is tapped. This widget never touches the
/// Navigator itself.
class AmountKeypad extends ConsumerStatefulWidget {
  const AmountKeypad({
    this.initial,
    this.onChanged,
    this.onSubmit,
    this.onClose,
    this.onCurrencyChanged,
    this.currency = 'IDR',
    this.title = 'Amount',
    this.workspaceTabs = false,
    super.key,
  });

  /// Null reads as zero.
  final Decimal? initial;
  final ValueChanged<Decimal>? onChanged;
  final ValueChanged<Decimal>? onSubmit;
  final VoidCallback? onClose;
  final ValueChanged<String>? onCurrencyChanged;
  final String currency;
  final String title;

  /// When true the keypad shows a tab per workspace currency
  /// ([workspaceCurrencyCodes]); the tabs auto-hide when the workspace has
  /// only its main currency. When false the keypad is a plain amount entry.
  final bool workspaceTabs;

  @override
  ConsumerState<AmountKeypad> createState() => _AmountKeypadState();
}

enum _CellKind { digit, op, ok }

class _Cell {
  const _Cell({required this.kind, required this.onTap, this.label, this.icon});

  factory _Cell.digit(String label, VoidCallback onTap) =>
      _Cell(kind: _CellKind.digit, label: label, onTap: onTap);
  factory _Cell.op(String label, VoidCallback onTap) =>
      _Cell(kind: _CellKind.op, label: label, onTap: onTap);
  factory _Cell.icon(IconData icon, String label, VoidCallback onTap) =>
      _Cell(kind: _CellKind.op, icon: icon, label: label, onTap: onTap);
  factory _Cell.ok(VoidCallback onTap) =>
      _Cell(kind: _CellKind.ok, label: 'OK', onTap: onTap);

  final _CellKind kind;
  final String? label;
  final IconData? icon;
  final VoidCallback onTap;
}

class _AmountKeypadState extends ConsumerState<AmountKeypad> {
  late String _display = _initialDisplay();
  late String _currency = widget.currency;
  String _pending = '';
  String? _op;

  /// True right after an operator, until a digit or backspace: a second
  /// operator then replaces the first instead of evaluating against 0.
  bool _awaitingOperand = false;

  /// As in Money Manager, the first digit typed over an existing amount (or
  /// over a result of =) starts a new one rather than adding to it.
  late bool _replaceOnDigit = _display != '0';

  @override
  void didUpdateWidget(AmountKeypad old) {
    super.didUpdateWidget(old);
    // The wallet picked behind the open keypad sets the currency.
    if (widget.currency != old.currency) _currency = widget.currency;
  }

  /// Digits as typed, grouped ("1.000,5"), keeping a trailing separator.
  static String _grouped(String raw) {
    final dot = raw.indexOf('.');
    final whole = dot == -1 ? raw : raw.substring(0, dot);
    final grouped = AmountFormat.number(
      Decimal.tryParse(whole) ?? Decimal.zero,
    );
    if (dot == -1) return grouped;
    final sep = NumberFormat.decimalPattern('id_ID').symbols.DECIMAL_SEP;
    return '$grouped$sep${raw.substring(dot + 1)}';
  }

  /// What the amount field shows while this keypad is open, e.g. "5 + 8".
  String get _entry {
    if (_op == null) return _grouped(_display);
    final left = '${_grouped(_pending)} $_op';
    return _awaitingOperand ? left : '$left ${_grouped(_display)}';
  }

  /// The value so far: the left operand while an operator waits for its
  /// right one, so "100 ×" is 100 rather than 0.
  Decimal get _value => _awaitingOperand
      ? (Decimal.tryParse(_pending) ?? Decimal.zero)
      : _evaluate();

  String _initialDisplay() {
    final v = widget.initial ?? Decimal.zero;
    return v == Decimal.zero ? '0' : v.toString();
  }

  Decimal get _current {
    final raw = _display.endsWith('.')
        ? _display.substring(0, _display.length - 1)
        : _display;
    return Decimal.tryParse(raw) ?? Decimal.zero;
  }

  void _emit() {
    widget.onChanged?.call(_value);
    FormDrawerScope.maybeOf(context)?.setEntry(_entry);
  }

  void _onDigit(String d) {
    setState(() {
      if (_replaceOnDigit) {
        _display = '0';
        _replaceOnDigit = false;
      }
      _awaitingOperand = false;
      if (d == '.') {
        if (_display.contains('.')) return;
        _display = '$_display.';
      } else if (_display == '0') {
        _display = d;
      } else {
        _display += d;
      }
    });
    _emit();
  }

  void _onBackspace() {
    setState(() {
      _replaceOnDigit = false;
      _awaitingOperand = false;
      _display = _display.length <= 1
          ? '0'
          : _display.substring(0, _display.length - 1);
    });
    _emit();
  }

  void _onOp(String op) {
    setState(() {
      _replaceOnDigit = false;
      if (!_awaitingOperand) {
        // Fold the operator already pending, so 100 × 3 + 50 is 350, not 53.
        _pending = _evaluate().toString();
        _display = '0';
      }
      _op = op;
      _awaitingOperand = true;
    });
    _emit();
  }

  /// Exact for + - ×; a division keeps four places, the API's money scale.
  Decimal _evaluate() {
    if (_op == null || _pending.isEmpty) return _current;
    final a = Decimal.tryParse(_pending) ?? Decimal.zero;
    final b = _current;
    switch (_op) {
      case '+':
        return a + b;
      case '-':
        return a - b;
      case '×':
        return a * b;
      case '÷':
        return b == Decimal.zero
            ? Decimal.zero
            : (a / b).toDecimal(scaleOnInfinitePrecision: 4);
    }
    return b;
  }

  void _onEquals() {
    setState(() {
      _display = _evaluate().toString();
      _pending = '';
      _op = null;
      _awaitingOperand = false;
      _replaceOnDigit = true;
    });
    _emit();
  }

  void _onOk() {
    final value = _value;
    widget.onChanged?.call(value);
    widget.onSubmit?.call(value);
  }

  void _onCurrency(String code) {
    setState(() => _currency = code);
    widget.onCurrencyChanged?.call(code);
  }

  @override
  Widget build(BuildContext context) {
    // Workspace currencies drive the tabs; show them only when the workspace
    // tracks more than its main currency.
    final codes = widget.workspaceTabs
        ? workspaceCurrencyCodes(ref)
        : const <String>[];
    final showTabs = codes.length > 1;

    // Money Manager's keypad: fixed rows from the top; the surface fills what
    // is left down to the screen edge. The currency bar always shows, if only
    // with the amount's own currency, so the keys sit where they do there.
    return Column(
      mainAxisSize: MainAxisSize.max,
      children: [
        FormDrawerHeader(
          title: widget.title,
          onClose: widget.onClose,
          actions: showTabs
              ? const [
                  Icon(CupertinoIcons.globe, color: DrawerMetrics.onHeader),
                  SizedBox(width: 12),
                ]
              : const [],
        ),
        _CurrencyTabs(
          codes: showTabs ? codes : [_currency],
          selected: _currency,
          onSelected: _onCurrency,
        ),
        Column(
          children: [
            _KeyRow(
              shaded: true,
              cells: [
                _Cell.op('+', () => _onOp('+')),
                _Cell.op('-', () => _onOp('-')),
                _Cell.op('×', () => _onOp('×')),
                _Cell.op('÷', () => _onOp('÷')),
              ],
            ),
            _KeyRow(
              cells: [
                _Cell.digit('7', () => _onDigit('7')),
                _Cell.digit('8', () => _onDigit('8')),
                _Cell.digit('9', () => _onDigit('9')),
                _Cell.op('=', _onEquals),
              ],
            ),
            _KeyRow(
              cells: [
                _Cell.digit('4', () => _onDigit('4')),
                _Cell.digit('5', () => _onDigit('5')),
                _Cell.digit('6', () => _onDigit('6')),
                _Cell.op(',', () => _onDigit('.')),
              ],
            ),
            _KeyRow(
              cells: [
                _Cell.digit('1', () => _onDigit('1')),
                _Cell.digit('2', () => _onDigit('2')),
                _Cell.digit('3', () => _onDigit('3')),
                _Cell.icon(
                  CupertinoIcons.delete_left,
                  'Backspace',
                  _onBackspace,
                ),
              ],
            ),
            _KeyRow(
              cells: [
                _Cell.digit('00', () => _onDigit('00')),
                _Cell.digit('0', () => _onDigit('0')),
                _Cell.digit('000', () => _onDigit('000')),
                _Cell.ok(_onOk),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _CurrencyTabs extends StatelessWidget {
  const _CurrencyTabs({
    required this.codes,
    required this.selected,
    required this.onSelected,
  });

  final List<String> codes;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: DrawerMetrics.currencyBarHeight,
      color: DrawerMetrics.currencyBar,
      child: Row(
        children: [
          for (final code in codes)
            Semantics(
              button: true,
              selected: code == selected,
              label: code,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(code),
                child: Container(
                  width: DrawerMetrics.currencyCellWidth,
                  alignment: Alignment.center,
                  color: code == selected
                      ? DrawerMetrics.currencyBarSelected
                      : null,
                  child: ExcludeSemantics(
                    child: Text(
                      AmountFormat.symbolFor(code),
                      maxLines: 1,
                      style: OewangFonts.sans(
                        color: DrawerMetrics.onHeader,
                        fontSize: OewangFonts.subtitle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sizes that draw each key as tall as Money Manager's: Hedvig's operators
/// run smaller than SF's, and its OK sits a little under its digits.
double _keyFontSize(_Cell cell) => switch (cell.kind) {
  _CellKind.ok => OewangFonts.titleLarge,
  _CellKind.op when cell.label != ',' => OewangFonts.headingLarge,
  _ => OewangFonts.keypad,
};

/// One row of keys, Money Manager's 54.5pt, split by hairlines.
class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.cells, this.shaded = false});
  final List<_Cell> cells;

  /// The operator row sits on Money Manager's grey.
  final bool shaded;

  @override
  Widget build(BuildContext context) {
    final ink = DrawerMetrics.ink(context);
    final line = BorderSide(color: DrawerMetrics.line(context), width: 0);
    return SizedBox(
      height: DrawerMetrics.keyRowHeight,
      child: Row(
        children: [
          for (final cell in cells)
            Expanded(
              child: Semantics(
                button: true,
                label: cell.label,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: cell.onTap,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cell.kind == _CellKind.ok
                          ? DrawerMetrics.ok
                          : (shaded
                                ? DrawerMetrics.shade(context)
                                : DrawerMetrics.surface(context)),
                      border: Border(right: line, bottom: line),
                    ),
                    child: ExcludeSemantics(
                      child: cell.icon != null
                          ? Icon(cell.icon, size: 26, color: ink)
                          : Text(
                              cell.label!,
                              style: OewangFonts.sans(
                                color: cell.kind == _CellKind.ok
                                    ? DrawerMetrics.onHeader
                                    : ink,
                                fontSize: _keyFontSize(cell),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Modal fallback — opens [AmountKeypad] as a fixed-height bottom sheet and
/// returns the confirmed value (OK) or `null` if dismissed.
class AmountKeypadSheet {
  const AmountKeypadSheet._();

  static Future<Decimal?> show(
    BuildContext context, {
    Decimal? initial,
    ValueChanged<Decimal>? onChanged,
    ValueChanged<String>? onCurrencyChanged,
    String currency = 'IDR',
    String title = 'Amount',
    bool workspaceTabs = false,
  }) {
    return showModalBottomSheet<Decimal>(
      context: context,
      backgroundColor: DrawerMetrics.surface(context),
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SizedBox(
          height: DrawerMetrics.height,
          child: AmountKeypad(
            initial: initial,
            title: title,
            currency: currency,
            workspaceTabs: workspaceTabs,
            onChanged: onChanged,
            onCurrencyChanged: onCurrencyChanged,
            onSubmit: (v) => Navigator.of(sheetContext).pop(v),
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    );
  }
}
