/// CHỈ cho test: dựng lại đúng từng byte của dữ liệu thử (so với bản tham
/// chiếu) và chạy dữ liệu thử chính thức của RFC 9180.
///
/// Các hàm ở đây nhận nonce, khoá tạm X25519, khoá tệp hay khoá gói từ bên gọi
/// (dùng lại một giá trị là trùng nonce, lộ nội dung) hoặc lộ phần ruột HPKE
/// (khoá, secret của ngữ cảnh, AES-128-GCM). Mã chạy thật KHÔNG nhập tệp này;
/// mọi khai báo đều gắn `@visibleForTesting`.
library;

export 'e2ee_core.dart'
    show
        HpkeContext,
        HpkeSuite,
        encryptFileWithKey,
        encryptMessageWithHeader,
        hpkeDeriveKeyPair,
        hpkeEncap,
        sealBackupWithNonce,
        sealEnvelopeWithEphemeral,
        sealHistoryWithKey,
        sealLinkResponseWithEphemeral,
        sealSecretStorageWithNonce;
