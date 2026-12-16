import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/design_system/components/webtui_components.dart';
import 'package:webtui_chat/design_system/theme/webtui_theme.dart';

void main() {
  const longText =
      'Một câu giải thích rất dài cần đọc trọn vẹn, không được cắt bớt ở cuối '
      'dù màn hình hẹp và chữ phải xuống nhiều dòng liên tiếp nhau.';

  Future<RenderParagraph> pumpRow(
    WidgetTester tester, {
    int titleMaxLines = 1,
    int? subtitleMaxLines = 2,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: WebTuiTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: WebTuiSettingRow(
              title: 'Tiêu đề',
              subtitle: longText,
              icon: Icons.info_outline,
              titleMaxLines: titleMaxLines,
              subtitleMaxLines: subtitleMaxLines,
            ),
          ),
        ),
      ),
    );
    return tester.renderObject<RenderParagraph>(find.text(longText));
  }

  testWidgets('mặc định dòng phụ tối đa 2 dòng, cắt bằng dấu ...', (
    tester,
  ) async {
    final paragraph = await pumpRow(tester);
    expect(paragraph.maxLines, 2);
    expect(paragraph.didExceedMaxLines, isTrue);
  });

  testWidgets('subtitleMaxLines null: dòng phụ hiện trọn', (tester) async {
    final paragraph = await pumpRow(tester, subtitleMaxLines: null);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.size.height, greaterThan(60));
  });

  testWidgets('titleMaxLines đổi số dòng tiêu đề', (tester) async {
    await pumpRow(tester, titleMaxLines: 2);
    expect(tester.widget<Text>(find.text('Tiêu đề')).maxLines, 2);
  });
}
