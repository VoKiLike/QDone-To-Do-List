import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';

/// Independent controls can have their own vertical viewport (for example
/// EditableText). Its scroll still bubbles for framework/selection listeners
/// but must not be interpreted as content sliding under the route title.
class QDoneMastheadScrollExclusion extends InheritedWidget {
  const QDoneMastheadScrollExclusion({super.key, required super.child});
  @override
  bool updateShouldNotify(QDoneMastheadScrollExclusion oldWidget) => false;
}

/// The page fills the viewport (also behind the system status bar). Its first
/// scrollable item reserves the *measured* toolbar, not a guessed 56dp.
/// Headers may wrap at large text scales. No duplicate title for measurement,
/// postframe setState, extra blur pass, or animation on scroll.
class QDoneRouteMasthead extends StatefulWidget {
  const QDoneRouteMasthead({
    super.key,
    required this.header,
    required this.body,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
  });

  final Widget header;
  final Widget Function(BuildContext, double topInset) body;
  final EdgeInsetsGeometry padding;

  @override
  State<QDoneRouteMasthead> createState() => _RouteMastheadState();
}

class _RouteMastheadState extends State<QDoneRouteMasthead> {
  final _underlap = ValueNotifier(false);
  bool _requested = false;
  bool _queued = false;
  void _update(ScrollMetrics m, int depth, BuildContext? source) {
    if (depth != 0 ||
        m.axis != Axis.vertical ||
        source?.getInheritedWidgetOfExactType<QDoneMastheadScrollExclusion>() !=
            null) {
      return;
    }
    final next =
        (m.axisDirection == AxisDirection.up ? m.extentAfter : m.extentBefore) >
        .5;
    if (_requested == next) return;
    _requested = next;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_queued) return;
      _queued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _queued = false;
        if (mounted) _underlap.value = _requested;
      });
    } else {
      _underlap.value = next;
    }
  }

  @override
  void dispose() {
    _underlap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canvas = AppColors.tokens(context).canvas;
    return ClipRect(
      child: CustomMultiChildLayout(
        delegate: _MastheadLayout(),
        // Draw content first, then a single isolated backdrop, then controls.
        children: [
          LayoutId(
            id: _Part.content,
            child: LayoutBuilder(
              builder: (context, c) =>
                  NotificationListener<ScrollMetricsNotification>(
                    onNotification: (n) {
                      _update(n.metrics, n.depth, n.context);
                      return false;
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        _update(n.metrics, n.depth, n.context);
                        return false;
                      },
                      child: widget.body(
                        context,
                        (c as _ViewportConstraints).headerExtent,
                      ),
                    ),
                  ),
            ),
          ),
          LayoutId(
            id: _Part.glass,
            child: IgnorePointer(
              child: ValueListenableBuilder<bool>(
                valueListenable: _underlap,
                builder: (context, scrolled, _) => QDoneFeatheredGlass(
                  sampleBackdrop: scrolled,
                  key: const ValueKey('route-masthead-feather'),
                  edge: AxisDirection.down,
                  feather: 52,
                  tint: canvas.withValues(alpha: scrolled ? .84 : .22),
                ),
              ),
            ),
          ),
          LayoutId(
            id: _Part.controls,
            child: SafeArea(
              bottom: false,
              left: false,
              right: false,
              child: Padding(
                padding: widget.padding,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: widget.header,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Part { content, glass, controls }

/// Controls are measured first but painted last. A custom constraint passes
/// that size into the body's LayoutBuilder within this same layout pass.
class _ViewportConstraints extends BoxConstraints {
  _ViewportConstraints(super.size, this.headerExtent) : super.tight();
  final double headerExtent;
  @override
  bool operator ==(Object other) =>
      other is _ViewportConstraints &&
      other.headerExtent == headerExtent &&
      super == other;
  @override
  int get hashCode => Object.hash(super.hashCode, headerExtent);
}

class _MastheadLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final h = layoutChild(
      _Part.controls,
      BoxConstraints.tightFor(
        width: size.width,
      ).copyWith(maxHeight: size.height),
    ).height;
    layoutChild(_Part.glass, BoxConstraints.tight(Size(size.width, h + 36)));
    layoutChild(_Part.content, _ViewportConstraints(size, h));
    for (final part in _Part.values) {
      positionChild(part, Offset.zero);
    }
  }

  @override
  bool shouldRelayout(_MastheadLayout old) => false;
}

class QDoneRouteHeading extends StatelessWidget {
  const QDoneRouteHeading(
    this.title, {
    super.key,
    this.back = false,
    this.leading,
    this.actions = const [],
    this.large = false,
    this.sidebar = true,
  });
  final String title;
  final bool back, large, sidebar;
  final Widget? leading;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Row(
      children: [
        if (leading != null)
          leading!
        else if (back && Navigator.of(context).canPop())
          const BackButton(),
        if (sidebar) const QDoneSidebarButton(),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: (large ? type.headlineMedium : type.titleLarge)?.copyWith(
                fontWeight: large ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
        ),
        ...actions,
      ],
    );
  }
}
