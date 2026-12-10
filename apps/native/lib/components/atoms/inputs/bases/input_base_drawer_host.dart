import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';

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
class FormDrawerHost extends StatefulWidget {
  const FormDrawerHost({required this.child, super.key});

  final Widget child;

  @override
  State<FormDrawerHost> createState() => _FormDrawerHostState();
}

class _FormDrawerHostState extends State<FormDrawerHost> {
  final FormDrawerController _controller = FormDrawerController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
          // A real split: the form occupies the top, the input panel the bottom.
          // Flat, square, full-width — no scrim, no rounded corners.
          final split = Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: open ? 0 : (keyboard > inset ? keyboard : inset),
                  ),
                  child: widget.child,
                ),
              ),
              if (open)
                ColoredBox(
                  color: DrawerMetrics.surface(context),
                  child: SizedBox(
                    height: _controller.height + inset,
                    child: _AnimatedDrawerBody(
                      child: KeyedSubtree(
                        key: ValueKey(_controller.activeId),
                        child: _controller.builder!(context),
                      ),
                    ),
                  ),
                ),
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
