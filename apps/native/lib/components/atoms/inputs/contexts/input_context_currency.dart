import 'package:decimal/decimal.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_header.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_row.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/core/format/amount_format.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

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

  return inputFieldLayout(
    context,
    widget,
    label: label,
    onTap: open,
    // A zero amount reads as untouched, the way Money Manager leaves Amount
    // empty, but still names its currency so the wallet's currency is known
    // before typing (OEW-121).
    value: (widget.amount ?? Decimal.zero) == Decimal.zero
        ? Text(
            widget.placeholder.isEmpty ? currency : widget.placeholder,
            style: OewangFonts.sans(
              color: palette.mutedForeground,
              fontSize: 15,
            ),
          )
        : Text(
            AmountFormat.currency(
              widget.amount ?? Decimal.zero,
              currency: currency,
              useCode: true,
            ),
            style: OewangFonts.currency(
              color: widget.valueColor ?? palette.foreground,
              fontSize: 16,
            ),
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
  factory _Cell.icon(IconData icon, VoidCallback onTap) =>
      _Cell(kind: _CellKind.op, icon: icon, onTap: onTap);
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

  void _emit() => widget.onChanged?.call(_current);

  void _onDigit(String d) {
    setState(() {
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
      _awaitingOperand = false;
      _display = _display.length <= 1
          ? '0'
          : _display.substring(0, _display.length - 1);
    });
    _emit();
  }

  void _onOp(String op) {
    setState(() {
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
    });
    _emit();
  }

  void _onOk() {
    final value = _evaluate();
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

    return Column(
      mainAxisSize: MainAxisSize.max,
      children: [
        FormDrawerHeader(
          title: widget.title,
          onClose: widget.onClose,
          actions: showTabs
              ? const [
                  Icon(
                    CupertinoIcons.globe,
                    color: DrawerMetrics.onHeader,
                    size: 22,
                  ),
                  SizedBox(width: 8),
                ]
              : const [],
        ),
        if (showTabs)
          _CurrencyTabs(
            codes: codes,
            selected: _currency,
            onSelected: _onCurrency,
          ),
        Expanded(
          child: Column(
            children: [
              _KeyRow(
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
                  _Cell.icon(CupertinoIcons.delete_left, _onBackspace),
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
    return Material(
      color: DrawerMetrics.currencyBar,
      child: Row(
        children: [
          for (final code in codes)
            InkWell(
              onTap: () => onSelected(code),
              child: Container(
                color: code == selected
                    ? DrawerMetrics.currencyBarSelected
                    : null,
                height: 40,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(
                  code,
                  style: OewangFonts.sans(
                    color: DrawerMetrics.onHeader,
                    fontSize: 16,
                    fontWeight: code == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One row of keys that stretches to fill the available height; cells are
/// full-bleed with thin grid separators.
class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.cells});
  final List<_Cell> cells;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Color bg(_CellKind k) =>
        k == _CellKind.ok ? palette.primary : palette.background;
    Color fg(_CellKind k) =>
        k == _CellKind.ok ? palette.primaryForeground : palette.foreground;
    // Same token + weight as the category/account grid picker's cell border
    // (input_context_select.dart's _GridCell) for a consistent grid look
    // across every drawer panel.
    final gridLine = palette.border;
    return Expanded(
      child: Row(
        children: [
          for (final cell in cells)
            Expanded(
              // The border lives in a Stack on top of Material, not around
              // it — Material's opaque fill has zero inset from a
              // surrounding DecoratedBox, so it was painting directly over
              // the border on every previous attempt regardless of color.
              child: Stack(
                children: [
                  Material(
                    color: bg(cell.kind),
                    child: InkWell(
                      onTap: cell.onTap,
                      child: Center(
                        child: cell.icon != null
                            ? Icon(cell.icon, size: 24, color: fg(cell.kind))
                            : Text(
                                cell.label!,
                                style: OewangFonts.sans(
                                  color: fg(cell.kind),
                                  // Money Manager's OK sits a little smaller
                                  // than its digits.
                                  fontSize: cell.kind == _CellKind.ok ? 17 : 19,
                                ),
                              ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        // Right+bottom only — Border.all on every cell
                        // double-thickness'd each interior seam (this cell's
                        // right edge plus the next cell's left edge, stacked).
                        decoration: BoxDecoration(
                          border: Border(
                            right: BorderSide(color: gridLine),
                            bottom: BorderSide(color: gridLine),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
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
