import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_header.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/input.dart';

class FormDrawerController extends ChangeNotifier {
  String? _id;
  WidgetBuilder? _builder;
  double _height = DrawerMetrics.height;

  String? get activeId => _id;
  bool get isOpen => _builder != null;
  WidgetBuilder? get builder => _builder;

  /// The open panel's height above the bottom safe-area inset.
  double get height => _height;

  String? _entry;

  /// What the open panel has typed so far, e.g. the keypad's "5 + 8", for
  /// its field to show in place of its value. Cleared when the panel goes.
  String? get entry => _entry;

  void setEntry(String? entry) {
    if (_entry == entry) return;
    _entry = entry;
    notifyListeners();
  }

  void open(
    String id,
    WidgetBuilder builder, {
    double height = DrawerMetrics.height,
  }) {
    if (_id == id && _builder != null) return; // already showing this field
    // Drop any text-field focus so its row stops looking "active" while a
    // picker/keypad panel is open.
    FocusManager.instance.primaryFocus?.unfocus();
    _id = id;
    _builder = builder;
    _height = height;
    _entry = null;
    notifyListeners();
  }

  void close() {
    if (_builder == null) return;
    _id = null;
    _builder = null;
    _entry = null;
    notifyListeners();
  }
}

/// Exposes the [FormDrawerController] to descendant fields without rebuilding
/// them (the controller instance is stable).
class FormDrawerScope extends InheritedWidget {
  const FormDrawerScope({
    required this.controller,
    required super.child,
    super.key,
  });

  final FormDrawerController controller;

  static FormDrawerController? maybeOf(BuildContext context) {
    final element = context
        .getElementForInheritedWidgetOfExactType<FormDrawerScope>();
    return (element?.widget as FormDrawerScope?)?.controller;
  }

  @override
  bool updateShouldNotify(FormDrawerScope oldWidget) =>
      controller != oldWidget.controller;
}

/// Wraps a form so its fields can open a shared, non-modal drawer pinned to the
/// bottom. Each panel sets its own height. When the host sits above the
/// bottom safe area (its screen uses `SafeArea(bottom: false)`), an open
/// panel runs down to the screen's edge as Money Manager's do, and the closed
/// form keeps clear of the inset. The host also keeps the form clear of the
/// keyboard when its screen sets `resizeToAvoidBottomInset: false`, so a panel
/// replacing the keyboard lands at the bottom at once rather than above the
/// keyboard while it slides away.
///
/// The system keyboard is dressed as one more panel: while a text field in
/// the form has focus, the same black header (its row's label and a close
/// button) rides on top of the keyboard. A panel that gives way to the
/// keyboard stays on screen until the keyboard has risen over it, so the
/// form never jumps down and back up in between.
class FormDrawerHost extends StatefulWidget {
  const FormDrawerHost({required this.child, super.key});

  final Widget child;

  @override
  State<FormDrawerHost> createState() => _FormDrawerHostState();
}

class _FormDrawerHostState extends State<FormDrawerHost> {
  final FormDrawerController _controller = FormDrawerController();

  // The last panel shown, kept so it can stay up while the keyboard rises.
  WidgetBuilder? _shownBuilder;
  String? _shownId;
  double _shownHeight = DrawerMetrics.height;
  bool _leaving = false;
  Timer? _handoff;

  // The focused text field's label while one has focus, and the last one so
  // the header can ride the keyboard back down after the field lets go.
  String? _typingTitle;
  String? _lastTitle;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onPanel);
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    _handoff?.cancel();
    FocusManager.instance.removeListener(_onFocus);
    _controller
      ..removeListener(_onPanel)
      ..dispose();
    super.dispose();
  }

  void _onPanel() {
    if (_controller.isOpen) {
      _shownBuilder = _controller.builder;
      _shownId = _controller.activeId;
      _shownHeight = _controller.height;
      _endHandoff();
      return;
    }
    if (_shownBuilder == null) return;
    setState(() => _leaving = true);
    if (_typingTitle != null) return _startHandoff();
    // A pick that moves on to a text field (account -> Note) closes the
    // panel first and focuses a frame later; wait that long before letting
    // the panel go, so the keyboard can take over from it.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      SchedulerBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted && _typingTitle == null) _endHandoff();
        })
        // Nothing else may ask for that second frame.
        ..scheduleFrame();
    });
  }

  void _onFocus() {
    final title = _focusedTextTitle();
    if (title == _typingTitle) return;
    setState(() {
      _typingTitle = title;
      if (title != null) _lastTitle = title;
    });
    if (title == null) return;
    if (_controller.isOpen) {
      _controller.close(); // -> _onPanel, which starts the hand-off
    } else if (_leaving) {
      _startHandoff();
    }
  }

  // shortcut: a fixed wait stands in for "the keyboard has finished rising"
  // when it ends lower than the panel; build() ends it early otherwise.
  void _startHandoff() {
    _handoff?.cancel();
    _handoff = Timer(const Duration(milliseconds: 350), _endHandoff);
  }

  void _endHandoff() {
    _handoff?.cancel();
    if (!mounted || !_leaving) return;
    setState(() => _leaving = false);
  }

  /// The label of the focused text field when it sits in this form, or null.
  String? _focusedTextTitle() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || !focused.mounted) return null;
    if (focused.findAncestorWidgetOfExactType<EditableText>() == null) {
      return null;
    }
    if (focused.findAncestorStateOfType<_FormDrawerHostState>() != this) {
      return null;
    }
    final input = focused.findAncestorWidgetOfExactType<Input>();
    return focused.findAncestorWidgetOfExactType<FormFieldRow>()?.label ??
        input?.label ??
        input?.hintText ??
        '';
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return FormDrawerScope(
      controller: _controller,
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final open = _controller.isOpen;
          final panel = open || _leaving ? _shownBuilder : null;
          final height = open ? _controller.height : _shownHeight;
          // The keyboard has covered the panel it replaces: let it go now
          // rather than at the end of the fixed wait.
          if (!open &&
              _leaving &&
              _typingTitle != null &&
              keyboard + DrawerMetrics.headerHeight >= height + inset) {
            SchedulerBinding.instance.addPostFrameCallback(
              (_) => _endHandoff(),
            );
          }
          final title = _typingTitle ?? (keyboard > 0 ? _lastTitle : null);
          final typing = panel == null && title != null;
          // A real split: the form occupies the top, the input panel the bottom.
          // Flat, square, full-width — no scrim, no rounded corners.
          final split = Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: panel != null || typing
                        ? 0
                        : (keyboard > inset ? keyboard : inset),
                  ),
                  child: widget.child,
                ),
              ),
              if (panel != null)
                ColoredBox(
                  color: DrawerMetrics.surface(context),
                  child: SizedBox(
                    height: height + inset,
                    // A panel on its way out only waits to be covered.
                    child: IgnorePointer(
                      ignoring: !open,
                      child: _AnimatedDrawerBody(
                        child: KeyedSubtree(
                          key: ValueKey(open ? _controller.activeId : _shownId),
                          child: panel(context),
                        ),
                      ),
                    ),
                  ),
                )
              else if (typing) ...[
                FormDrawerHeader(
                  title: title,
                  onClose: () => FocusManager.instance.primaryFocus?.unfocus(),
                ),
                SizedBox(height: keyboard),
              ],
            ],
          );
          // Android's back key closes an open panel before the form: the
          // panel is not a route, so back would otherwise drop the whole form
          // and what was typed. iOS keeps its swipe back, which needs canPop.
          return PopScope(
            canPop: !open || defaultTargetPlatform != TargetPlatform.android,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _controller.close();
            },
            child: split,
          );
        },
      ),
    );
  }
}

/// Cross-fades drawer content on swap without changing the (fixed) height.
class _AnimatedDrawerBody extends StatelessWidget {
  const _AnimatedDrawerBody({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 140),
      // A panel fading out keeps its own height, clipped, so the taller
      // calendar does not overflow the shorter panel replacing it.
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topCenter,
        children: [
          for (final previous in previousChildren)
            Positioned.fill(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  // The tallest panel, so a grid panel still gets a bound.
                  maxHeight:
                      DrawerMetrics.calendarHeight +
                      MediaQuery.paddingOf(context).bottom,
                  child: previous,
                ),
              ),
            ),
          ?currentChild,
        ],
      ),
      child: child,
    );
  }
}
