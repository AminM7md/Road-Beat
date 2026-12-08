import 'package:material_ui/material_ui.dart';
import '../theme/colors.dart';
import '../utils/responsive.dart';

/// Chip that opens "scan folder / pick files" choices.
class ImportMenuButton extends StatelessWidget {
  const ImportMenuButton({
    super.key,
    required this.label,
    required this.folderLabel,
    required this.filesLabel,
    required this.onScanFolder,
    required this.onPickFiles,
  });

  final String label;
  final String folderLabel;
  final String filesLabel;
  final VoidCallback onScanFolder;
  final VoidCallback onPickFiles;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      color: AppColors.folderCardSurface,
      onSelected: (choice) =>
          choice == 'folder' ? onScanFolder() : onPickFiles(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'folder',
          child: Text(
            folderLabel,
            style: const TextStyle(color: AppColors.textPrimary),
          ),
        ),
        PopupMenuItem(
          value: 'files',
          child: Text(
            filesLabel,
            style: const TextStyle(color: AppColors.textPrimary),
          ),
        ),
      ],
      child: Container(
        height: context.tap(38),
        padding: EdgeInsets.symmetric(
          horizontal: context.s(context.isCompact ? 18 : 24),
        ),
        decoration: BoxDecoration(
          color: AppColors.chipSurface,
          borderRadius: BorderRadius.circular(context.s(19)),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: AppColors.textChip,
            fontSize: context.fs(12),
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
