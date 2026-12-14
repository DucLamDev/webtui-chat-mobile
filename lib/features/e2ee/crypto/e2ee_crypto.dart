/// Lõi mã hoá đầu cuối v1 (đặc tả E2EE v1): API cho mã chạy thật.
///
/// Mọi hàm mã hoá ở đây tự sinh nonce, salt, khoá tạm X25519, khoá tệp và
/// khoá gói bằng nguồn ngẫu nhiên an toàn của hệ điều hành. Các hàm nhận những
/// giá trị đó từ bên gọi (dùng lại một giá trị là trùng nonce AES-GCM / HPKE,
/// lộ nội dung) và phần ruột HPKE chỉ có ở `testing.dart`, dành cho test.
library;

export 'e2ee_core.dart'
    hide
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
