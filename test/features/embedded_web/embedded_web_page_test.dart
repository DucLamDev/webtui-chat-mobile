import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webtui_chat/features/embedded_web/application/embedded_web_access.dart';
import 'package:webtui_chat/features/embedded_web/domain/embedded_web_page.dart';

final _admin = EmbeddedWebPage(
  id: 'admin',
  title: 'Trang quản trị',
  startUri: Uri.parse('https://chat.vpsttt.com/admin/?from=app'),
);

final _autosocial = EmbeddedWebPage(
  id: 'autosocial',
  title: 'AutoSocial',
  startUri: Uri.parse('https://autosocial.vpsttt.vn'),
);

EmbeddedWebNavigation _decide(EmbeddedWebPage page, String url) =>
    decideEmbeddedWebNavigation(page, Uri.parse(url));

void main() {
  test('trang nhúng chỉ nhận https, không tài khoản / fragment', () {
    for (final url in const [
      'http://chat.vpsttt.com/admin/',
      'https://a@chat.vpsttt.com/admin/',
      'https://chat.vpsttt.com/admin/#x',
      'javascript:alert(1)',
      'chat.vpsttt.com/admin',
    ]) {
      expect(
        () => EmbeddedWebPage(id: 'x', title: 'x', startUri: Uri.parse(url)),
        throwsArgumentError,
        reason: url,
      );
    }
    expect(_admin.origin, 'https://chat.vpsttt.com');
    expect(_admin.scopePath, '/admin');
    expect(_autosocial.scopePath, '');
    expect(_autosocial.host, 'autosocial.vpsttt.vn');
  });

  test('trang quản trị: chỉ ở lại trong /admin của đúng origin', () {
    for (final url in const [
      'https://chat.vpsttt.com/admin/',
      'https://chat.vpsttt.com/admin',
      'https://chat.vpsttt.com/admin/users?page=2',
      'https://CHAT.vpsttt.com:443/admin/roles',
      'about:blank',
    ]) {
      expect(_decide(_admin, url), EmbeddedWebNavigation.allow, reason: url);
    }
    for (final url in const [
      // Cùng origin nhưng ngoài trang quản trị (web chat, API, đăng nhập SSO).
      'https://chat.vpsttt.com/',
      'https://chat.vpsttt.com/administrator',
      'https://chat.vpsttt.com/admin/../api/v1/auth/oidc/start',
      'https://chat.vpsttt.com:8443/admin/',
      'https://evil.example/admin/',
      'https://chat.vpsttt.com.evil.example/admin/',
      'http://chat.vpsttt.com/admin/',
      'mailto:hotro@vpsttt.com',
      'tel:19001234',
    ]) {
      expect(_decide(_admin, url), EmbeddedWebNavigation.external, reason: url);
    }
  });

  test('nút "Về giao diện chat" (webtui://chat) đóng màn', () {
    expect(_decide(_admin, 'webtui://chat'), EmbeddedWebNavigation.close);
    expect(_decide(_admin, 'webtui://chat/'), EmbeddedWebNavigation.close);
    expect(_decide(_admin, 'WEBTUI://Chat'), EmbeddedWebNavigation.close);
    // Liên kết vào app khác thì không làm gì.
    expect(
      _decide(_admin, 'webtui://chat/channels/1'),
      EmbeddedWebNavigation.block,
    );
    expect(_decide(_admin, 'webtui://ide/return'), EmbeddedWebNavigation.block);
  });

  test('kiểu địa chỉ nguy hiểm luôn bị chặn', () {
    for (final url in const [
      'javascript:alert(1)',
      'data:text/html,<script>1</script>',
      'file:///etc/passwd',
      'intent://scan/#Intent;scheme=zxing;end',
      'content://com.android.contacts/contacts',
      'blob:https://autosocial.vpsttt.vn/1234',
      'about:config',
      'https://user@autosocial.vpsttt.vn.evil.example/',
    ]) {
      expect(
        _decide(_autosocial, url),
        EmbeddedWebNavigation.block,
        reason: url,
      );
    }
  });

  test('AutoSocial: cả trang của đúng tên miền ở lại, trang khác ra ngoài', () {
    expect(
      _decide(_autosocial, 'https://autosocial.vpsttt.vn/campaigns/1'),
      EmbeddedWebNavigation.allow,
    );
    for (final url in const [
      // API và trang đăng nhập Facebook / Google: mở bằng trình duyệt.
      'https://apiautosocial.vpsttt.vn/api/v1/oauth/facebook',
      'https://www.facebook.com/v19.0/dialog/oauth',
      'https://accounts.google.com/o/oauth2/v2/auth',
    ]) {
      expect(
        _decide(_autosocial, url),
        EmbeddedWebNavigation.external,
        reason: url,
      );
    }
  });

  test('trang quản trị trong app: chỉ https và chỉ Android / iOS', () {
    final https = Uri.parse('https://chat.vpsttt.com/admin/?from=app');
    final page = adminWebPageFor(https, platform: TargetPlatform.android);
    expect(page?.id, 'admin');
    expect(page?.startUri, https);
    expect(adminWebPageFor(https, platform: TargetPlatform.iOS), isNotNull);
    // Máy chủ thử chạy http hoặc nền tảng không có WebView: mở trình duyệt.
    expect(
      adminWebPageFor(
        Uri.parse('http://localhost:8080/admin/?from=app'),
        platform: TargetPlatform.android,
      ),
      isNull,
    );
    expect(adminWebPageFor(https, platform: TargetPlatform.macOS), isNull);
    expect(adminWebPageFor(null, platform: TargetPlatform.android), isNull);
  });

  test('hộp thoại chỉ nhận từ chính trang (https, đúng origin)', () {
    for (final url in const [
      'https://chat.vpsttt.com/admin/',
      'https://chat.vpsttt.com/admin/users',
      // Không xét tiền tố đường dẫn: WebView có thể báo địa chỉ khung không
      // kèm đường dẫn; hộp "Xoá?" thật của trang không được bị chặn nhầm.
      'https://chat.vpsttt.com/',
      'https://CHAT.vpsttt.com:443',
    ]) {
      expect(isEmbeddedWebDialogSource(_admin, url), isTrue, reason: url);
    }
    for (final url in const [
      // Khung con bên thứ ba, trang lạ vừa lọt vào, khung trống, http.
      'https://ads.example/frame',
      'https://evil.example/admin/',
      'https://chat.vpsttt.com.evil.example/admin/',
      'https://a@chat.vpsttt.com/admin/',
      'about:blank',
      'about:srcdoc',
      'http://chat.vpsttt.com/admin/',
      '',
    ]) {
      expect(isEmbeddedWebDialogSource(_admin, url), isFalse, reason: url);
    }
  });

  test(
    'cùng tài liệu: bỏ khác biệt chữ hoa, cổng mặc định, "/" gốc, fragment',
    () {
      expect(
        isSameEmbeddedWebDocument(
          'https://autosocial.vpsttt.vn',
          'https://AutoSocial.vpsttt.vn:443/#top',
        ),
        isTrue,
      );
      expect(
        isSameEmbeddedWebDocument(
          'https://autosocial.vpsttt.vn/a?x=1',
          'https://autosocial.vpsttt.vn/a?x=1',
        ),
        isTrue,
      );
      // Ảnh / khung con khác trang chính: không che cả màn.
      expect(
        isSameEmbeddedWebDocument(
          'https://cdn.example/logo.png',
          'https://autosocial.vpsttt.vn/',
        ),
        isFalse,
      );
      expect(
        isSameEmbeddedWebDocument(
          'https://autosocial.vpsttt.vn/a',
          'https://autosocial.vpsttt.vn/b',
        ),
        isFalse,
      );
    },
  );
}
