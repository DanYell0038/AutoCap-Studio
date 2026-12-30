import 'package:autocap_studio/core/theme/app_colors.dart';
import 'package:autocap_studio/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Carbon Hardware theme uses neutral grading greys, Bone White primary, '
      'Vermilion signal, and disables Material 3 surface tint', () {
    final theme = buildStudioTheme();

    expect(theme.scaffoldBackgroundColor, const Color(0xFF09090B));
    expect(theme.colorScheme.surface, const Color(0xFF121214));
    expect(theme.colorScheme.primary, const Color(0xFFF3F3F5));
    expect(theme.colorScheme.onPrimary, const Color(0xFF09090B));
    expect(theme.colorScheme.secondary, const Color(0xFFF05A28));
    expect(AppColors.signal, const Color(0xFFF05A28));
    expect(theme.colorScheme.surfaceTint, Colors.transparent);
    expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
    expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
    expect(theme.bottomSheetTheme.surfaceTintColor, Colors.transparent);
    expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
    expect(theme.navigationBarTheme.surfaceTintColor, Colors.transparent);
  });
}
