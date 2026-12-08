import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import '../utils/responsive.dart';

/// SVG asset that scales with the screen.
class SvgIcon extends StatelessWidget {
  const SvgIcon(this.asset, {super.key, required this.size});

  final String asset;
  final double size;

  @override
  Widget build(BuildContext context) {
    final d = context.s(size);
    return SvgPicture.asset(asset, width: d, height: d);
  }
}
