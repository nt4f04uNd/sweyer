import 'package:material_ui/material_ui.dart';
import 'package:sweyer/sweyer.dart';

class SweyerTabBar extends StatelessWidget {
  const SweyerTabBar({
    super.key,
    required this.controller,
    required this.tabs,
    this.onTap,
    this.isScrollable = true,
  });

  static const height = 44.0;

  final TabController controller;
  final List<Widget> tabs;
  final ValueChanged<int>? onTap;
  final bool isScrollable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = TabBar(
      isScrollable: isScrollable,
      controller: controller,
      indicatorWeight: 5.0,
      indicatorPadding: const EdgeInsets.only(top: 40.0),
      splashBorderRadius: const BorderRadius.all(Radius.circular(8.0)),
      indicator: BoxDecoration(
        color: theme.colorScheme.primary,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(3.0),
          topRight: Radius.circular(3.0),
        ),
      ),
      labelPadding: const EdgeInsets.only(left: 20.0, right: 20.0, top: 5.0),
      labelColor: theme.textTheme.titleLarge!.color,
      indicatorSize: TabBarIndicatorSize.label,
      unselectedLabelColor: theme.colorScheme.onSurface.withValues(alpha: 0.6),
      labelStyle: theme.textTheme.titleLarge!.copyWith(
        fontSize: 15.0,
        fontWeight: FontWeight.w900,
      ),
      onTap: onTap,
      tabs: [
        for (final tab in tabs)
          Padding(
            padding: const EdgeInsets.only(left: 2.0, right: 2.0, top: 2.0),
            child: Tab(child: tab),
          ),
      ],
    );
    return Theme(
      data: theme.copyWith(
        splashFactory: NFListTileInkRipple.splashFactory,
        canvasColor: theme.colorScheme.secondary,
      ),
      child: ScrollConfiguration(
        behavior: const GlowlessScrollBehavior(),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5.0),
              child: isScrollable ? bar : IntrinsicWidth(child: bar),
            ),
          ),
        ),
      ),
    );
  }
}
