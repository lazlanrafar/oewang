import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_date.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_select.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_text.dart';
import 'package:oewang/components/atoms/inputs/input_context.dart';
import 'package:oewang/components/atoms/inputs/input_label_position.dart';
import 'package:oewang/components/atoms/inputs/input_variant.dart';

export 'package:oewang/components/atoms/inputs/contexts/input_context_select.dart'
    show EntitySelect;
export 'package:oewang/components/atoms/inputs/input_context.dart';
export 'package:oewang/components/atoms/inputs/input_label_position.dart';
export 'package:oewang/components/atoms/inputs/input_variant.dart';

/// The one input component for the app. Pick a [context] for behaviour and a
/// [variant] for the look — there is no other input/field/select widget.
///
/// - `text` / `accounts` — typed [TextField]; `variant` chooses the border.
/// - `currency` — labelled row that opens the **keypad drawer** (`Rp 1.000.000`).
/// - `date` — labelled row that opens the **calendar drawer**.
/// - `select` — labelled row that opens an **entity picker drawer** (pass
///   [entity]), or a plain tappable row (pass [displayValue] + [onTap]).
///
/// Each context's render code (and its drawer/sheet) lives in `contexts/`; this
/// widget only holds the shared props + state and dispatches in [build].
///
/// ```dart
/// Input(controller: c, variant: InputVariant.outlined);                 // text
/// Input(context: InputContext.currency, amount: v, onAmountChanged: f); // keypad
/// Input(context: InputContext.date, date: d, onDateChanged: f);         // calendar
/// Input(context: InputContext.select, entity: EntitySelect<Category>(   // picker
///   value: cat, items: cats, labelOf: (c) => c.name, idOf: (c) => c.id,
///   onSelected: pick));
/// ```
class Input extends StatefulWidget {
  const Input({
    this.context = InputContext.text,
    this.variant = InputVariant.underline,
    this.label,
    // row layout (currency / date / select)
    this.labelPosition = InputLabelPosition.left,
    this.labelWidth = 84,
    this.height,
    this.showBorder = false,
    this.drawerId,
    this.valueColor,
    this.trailing,
    this.placeholder = '',
    // text / accounts
    this.controller,
    this.focusNode,
    this.hintText,
    this.leadingIcon,
    this.autofocus = false,
    this.clearable = false,
    this.obscureText = false,
    this.maxLines = 1,
    this.minLines,
    this.keyboardType,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
    // currency
    this.amount,
    this.onAmountChanged,
    this.onAmountSubmitted,
    this.currency = 'IDR',
    this.onCurrencyChanged,
    // date
    this.date,
    this.onDateChanged,
    this.datePattern = 'EEE, dd/MM/yyyy',
    this.firstDate,
    this.lastDate,
    // select
    this.entity,
    this.displayValue,
    this.onTap,
    super.key,
  }) : assert(
         (context != InputContext.currency && context != InputContext.amount) ||
             onAmountChanged != null,
         'currency/amount Input needs onAmountChanged',
       ),
       assert(
         context != InputContext.date || onDateChanged != null,
         'date Input needs onDateChanged',
       ),
       assert(
         context != InputContext.select || entity != null || onTap != null,
         'select Input needs an entity or onTap',
       );

  final InputContext context;
  final InputVariant variant;
  final String? label;

  // row layout

  /// `left` is the two-column row (label left, value right); `top` stacks the
  /// label above the field. Either way [variant] is drawn around the value area
  /// (use `InputVariant.none` for plain). Currency / date / select only.
  final InputLabelPosition labelPosition;
  final double labelWidth;
  final double? height;
  final bool showBorder;

  /// Unique drawer id within a form (currency / date / select). Defaults to
  /// [label].
  final String? drawerId;

  /// Tints the displayed value (currency / select).
  final Color? valueColor;

  /// Widget after the value (currency / select), e.g. a "Fees" button.
  final Widget? trailing;

  /// Muted text shown when a select has no value.
  final String placeholder;

  // text / accounts
  final TextEditingController? controller;

  /// Lets an external widget (e.g. [Autocomplete]'s `fieldViewBuilder`) drive
  /// focus while still rendering through the shared underline/outlined look.
  final FocusNode? focusNode;
  final String? hintText;

  /// `text` only: an icon inside the field before the text, in the
  /// placeholder's grey (the search magnifier).
  final IconData? leadingIcon;
  final bool autofocus;

  /// `text` only, with a [focusNode]: a clear button shows while the field
  /// is focused, as in Money Manager's Note.
  final bool clearable;
  final bool obscureText;

  /// `text` only. `> 1` (or null) makes a multi-line editor; pair with
  /// [minLines] for a min height. Newlines + multiline keyboard kick in
  /// automatically when this isn't 1.
  final int? maxLines;
  final int? minLines;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  // currency
  /// Null reads as zero. A [Decimal], never a double (D12).
  final Decimal? amount;
  final ValueChanged<Decimal>? onAmountChanged;

  /// Fires once, when the keypad's OK is tapped — unlike [onAmountChanged]
  /// (which fires on every keystroke), this is the "field committed" signal
  /// a caller can use to advance to the next field.
  final ValueChanged<Decimal>? onAmountSubmitted;
  final String currency;
  final ValueChanged<String>? onCurrencyChanged;

  // date
  final DateTime? date;
  final ValueChanged<DateTime>? onDateChanged;
  final String datePattern;
  final DateTime? firstDate;
  final DateTime? lastDate;

  // select
  final EntitySelect<dynamic>? entity;
  final String? displayValue;
  final VoidCallback? onTap;

  @override
  State<Input> createState() => _InputState();
}

class _InputState extends State<Input> {
  TextEditingController? _internal;
  TextEditingController get _controller =>
      widget.controller ?? (_internal ??= TextEditingController());

  late bool _obscured = widget.obscureText;
  late String _currency = widget.currency;

  @override
  void didUpdateWidget(covariant Input oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currency != widget.currency) _currency = widget.currency;
  }

  @override
  void dispose() {
    _internal?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Each context's render code lives in `contexts/`; this just dispatches and
    // hands over the state the stateful contexts need.
    switch (widget.context) {
      case InputContext.text:
      case InputContext.accounts:
        return buildTextContext(
          context,
          widget,
          controller: _controller,
          focusNode: widget.focusNode,
          obscured: _obscured,
          onToggleObscure: () => setState(() => _obscured = !_obscured),
        );
      case InputContext.currency:
      case InputContext.amount:
        return buildCurrencyContext(
          context,
          widget,
          currency: _currency,
          onAmountSubmitted: widget.onAmountSubmitted,
          // Workspace currency tabs only for the currency context; the plain
          // amount context never shows them.
          workspaceTabs: widget.context == InputContext.currency,
          onCurrencyChange: (code) {
            setState(() => _currency = code);
            widget.onCurrencyChanged?.call(code);
          },
        );
      case InputContext.date:
        return buildDateContext(context, widget);
      case InputContext.select:
        return buildSelectContext(context, widget);
    }
  }
}
