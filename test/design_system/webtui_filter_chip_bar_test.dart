import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';

void main() {
  Future<double> firstChipLeft(WidgetTester tester, {double? padding}) async {
    final chips = [
      const WebTuiFilterChipData(key: Key('chip_a'), label: 'Tất cả'),
      const WebTuiFilterChipData(key: Key('chip_b'), label: 'Chưa đọc'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: WebTuiTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: padding == null
                ? WebTuiFilterChipBar(
                    chips: chips,
                    selectedIndex: 0,
                    onSelected: (_) {},
                  )
                : WebTuiFilterChipBar(
                    chips: chips,
                    selectedIndex: 0,
                    onSelected: (_) {},
                    horizontalPadding: padding,
                  ),
          ),
        ),
      ),
    );
    return tester.getTopLeft(find.byKey(const Key('chip_a'))).dx;
  }

  testWidgets('mặc định lề 16 hai bên', (tester) async {
    expect(await firstChipLeft(tester), 16);
  });

  testWidgets('horizontalPadding 0: chip sát lề thẻ chứa', (tester) async {
    expect(await firstChipLeft(tester, padding: 0), 0);
  });
}
