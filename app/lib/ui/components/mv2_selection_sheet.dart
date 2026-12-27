import 'package:flutter/material.dart';

import '../../design_system/theme/mv2_theme.dart';
import '../../design_system/tokens/mv2_radius.dart';
import '../../design_system/tokens/mv2_spacing.dart';

/// Presents a token-styled single-choice bottom sheet.
Future<void> showMv2SelectionSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T option) labelOf,
  required ValueChanged<T> onSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.elevatedSurface,
    shape: const RoundedRectangleBorder(borderRadius: Mv2Radius.allXl),
    builder: (BuildContext sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * .8,
      ),
      child: SingleChildScrollView(
        child: _SelectionSheet<T>(
          title: title,
          options: options,
          selected: selected,
          labelOf: labelOf,
          onSelected: onSelected,
        ),
      ),
    ),
  );
}

/// Sheet body: title + one row per option, with a check mark on the selection.
class _SelectionSheet<T> extends StatelessWidget {
  const _SelectionSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final String title;
  final List<T> options;
  final T selected;
  final String Function(T option) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Mv2Spacing.x4,
              Mv2Spacing.x5,
              Mv2Spacing.x4,
              Mv2Spacing.x2,
            ),
            child: Text(
              title,
              style: context.text.sectionTitle.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          for (final T option in options)
            _SelectionOption(
              label: labelOf(option),
              selected: option == selected,
              onTap: () {
                Navigator.of(context).pop();
                onSelected(option);
              },
            ),
          const SizedBox(height: Mv2Spacing.x3),
        ],
      ),
    );
  }
}

class _SelectionOption extends StatelessWidget {
  const _SelectionOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: Mv2Spacing.minTapTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: Mv2Spacing.x4,
          vertical: Mv2Spacing.x3,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: context.text.body.copyWith(
                  color: selected ? colors.accent : colors.textPrimary,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: colors.accent),
          ],
        ),
      ),
    );
  }
}
