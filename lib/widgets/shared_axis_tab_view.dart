import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sweyer/sweyer.dart';

/// Animates tab changes with [SharedAxisTransition].
class SharedAxisTabView extends StatefulWidget {
  const SharedAxisTabView({
    super.key,
    required this.children,
    required this.controller,
    this.tabBuilder = _defaultTabBuilder,
    this.swipeEnabled = true,
  });

  static Widget _defaultTabBuilder(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }

  /// A list of widgets used as tabs.
  final List<Widget> children;

  /// Controls this widget's opened tab state.
  ///
  /// Must not be null and the length of it must match the [children] length.
  final TabController controller;

  final bool swipeEnabled;

  /// Allows to add hook into tab build process.
  /// Specifying this doesn't affect the animation this view provides by defaults.
  final RouteTransitionsBuilder tabBuilder;

  @override
  _SharedAxisTabViewState createState() => _SharedAxisTabViewState();
}

class _SharedAxisTabViewState extends State<SharedAxisTabView> {
  double dragDelta = 0.0;

  /// Whether can transition by swipe.
  bool canTransition = true;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    assert(() {
      if (controller.length != widget.children.length) {
        throw ArgumentError(
          "Controller's length property (${controller.length}) does not match the "
          "number of tabs (${widget.children.length}) present in TabBar's tabs property.",
        );
      }
      return true;
    }());
    return GestureDetector(
      onHorizontalDragStart: (_) {
        dragDelta = 0.0;
        canTransition = true;
      },
      onHorizontalDragUpdate: (details) {
        if (widget.swipeEnabled && canTransition) {
          dragDelta += details.delta.dx;
          if (dragDelta.abs() > 15.0) {
            if (dragDelta.sign > 0.0 && controller.index - 1 >= 0) {
              controller.animateTo(controller.index - 1);
              canTransition = false;
            } else if (dragDelta.sign < 0.0 && controller.index + 1 < controller.length) {
              controller.animateTo(controller.index + 1);
              canTransition = false;
            }
          }
        }
      },
      onHorizontalDragEnd: (_) {
        canTransition = false;
        dragDelta = 0.0;
      },
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) => IndexedTransitionSwitcher(
          index: controller.index,
          duration: const Duration(milliseconds: 200),
          reverse: controller.previousIndex > controller.index,
          children: widget.children,
          transitionBuilder:
              (
                Widget child,
                Animation<double> animation,
                Animation<double> secondaryAnimation,
              ) {
                return SharedAxisTransition(
                  transitionType: SharedAxisTransitionType.horizontal,
                  animation: animation,
                  secondaryAnimation: secondaryAnimation,
                  fillColor: Colors.transparent,
                  child: AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) => widget.tabBuilder(context, animation, secondaryAnimation, child!),
                  ),
                );
              },
        ),
      ),
    );
  }
}
