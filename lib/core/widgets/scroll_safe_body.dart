import 'package:material_ui/material_ui.dart';

/// Keeps a section inside the available head unit viewport. On short displays
/// the section uses the available height instead of adding a second page scroll.
class ScrollSafeBody extends StatelessWidget {
  const ScrollSafeBody({
    super.key,
    required this.minHeight,
    required this.child,
  });

  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight >= minHeight) return child;
        return SizedBox(height: constraints.maxHeight, child: child);
      },
    );
  }
}
