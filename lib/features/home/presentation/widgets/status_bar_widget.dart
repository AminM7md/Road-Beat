import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/constant/app_assets.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/svg_icon.dart';

class RoadBeatStatusBar extends StatefulWidget {
  final String sectionLabel;
  final bool isUsbConnected;
  final VoidCallback onTapUsbImport;

  const RoadBeatStatusBar({
    super.key,
    required this.sectionLabel,
    required this.isUsbConnected,
    required this.onTapUsbImport,
  });

  @override
  State<RoadBeatStatusBar> createState() => _RoadBeatStatusBarState();
}

class _RoadBeatStatusBarState extends State<RoadBeatStatusBar> {
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  String _formattedClock() {
    final hour12 = _now.hour % 12 == 0 ? 12 : _now.hour % 12;
    final min = _now.minute.toString().padLeft(2, '0');
    return '$hour12:$min';
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final connected = widget.isUsbConnected;
    final usbText = connected ? 'USB connected' : 'USB disconnected';

    return SizedBox(
      height: context.tap(40),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.sectionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: context.fs(12),
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: widget.onTapUsbImport,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: context.s(8)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: connected ? 1.0 : 0.45,
                      child: SvgIcon(AppAssets.statusUsb, size: 20),
                    ),
                    SizedBox(width: context.s(compact ? 6 : 9)),
                    Text(
                      compact ? (connected ? 'USB' : 'No USB') : usbText,
                      style: TextStyle(
                        color: connected
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontSize: context.fs(compact ? 12 : 13),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(width: context.s(compact ? 12 : 32)),
          Text(
            _formattedClock(),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: context.fs(compact ? 18 : 23),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
