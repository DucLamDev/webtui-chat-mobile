import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/app/startup_failure_app.dart';

void main() {
  final retryButton = find.byKey(const Key('startup_failure_retry_button'));

  testWidgets('hiện lời báo và nút Thử lại thay cho màn trắng; bấm thì chạy '
      'lại khởi động, khoá nút trong lúc chạy', (tester) async {
    final attempt = Completer<void>();
    var retries = 0;
    await tester.pumpWidget(
      StartupFailureApp(
        onRetry: () {
          retries++;
          return attempt.future;
        },
      ),
    );

    expect(find.text('Chưa mở được ứng dụng'), findsOneWidget);
    expect(tester.widget<FilledButton>(retryButton).onPressed, isNotNull);

    await tester.tap(retryButton);
    await tester.pump();
    expect(retries, 1);
    expect(tester.widget<FilledButton>(retryButton).onPressed, isNull);

    await tester.tap(retryButton, warnIfMissed: false);
    await tester.pump();
    expect(retries, 1, reason: 'đang chạy lại thì không chạy chồng');

    attempt.completeError(StateError('vẫn lỗi'));
    await tester.pump();
    expect(tester.widget<FilledButton>(retryButton).onPressed, isNotNull);
  });

  testWidgets('mở khoá máy rồi mở app (app quay lại màn hình) thì tự thử '
      'lại, không phải bấm', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      StartupFailureApp(
        onRetry: () async {
          retries++;
        },
      ),
    );

    // Máy khoá: app ra nền. Hệ điều hành báo từng bước như trên máy thật.
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    expect(retries, 0);

    // Mở khoá, mở app: quay lại màn hình.
    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    expect(retries, 1);
  });
}
