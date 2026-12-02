package com.vpsttt.webtui_chat

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Khoá xác nhận cho VPSTTT IDE (kênh `webtui/biometric`):
 *  - createStepKey / signWithStepKey / deleteStepKey: khoá xác nhận P-256 trong phần cứng an toàn (StrongBox,
 *    không có thì TEE), mỗi lần ký phải xác nhận bằng sinh trắc học mức mạnh (không nhận mật
 *    mã máy); thêm / xoá sinh trắc học thì khoá mất hiệu lực (`key_invalid`).
 * Dùng BiometricPrompt của framework (không cần androidx), nên giữ nguyên FlutterActivity.
 */
class IdeDeviceSecurity(private val activity: Activity) {
    companion object {
        private const val KEYSTORE = "AndroidKeyStore"
        // BiometricPrompt.BIOMETRIC_ERROR_NEGATIVE_BUTTON (= 13) không công khai trong SDK framework.
        private const val ERROR_NEGATIVE_BUTTON = 13
        // Khoá xác nhận: chỉ sinh trắc học mức mạnh.
        private const val STEP_AUTHENTICATORS = BiometricManager.Authenticators.BIOMETRIC_STRONG
        // Mã yêu cầu của màn mã mở máy (Android 7–9).
        private const val CONFIRM_REQUEST = 0x1DE5
    }

    fun handles(method: String) =
        method == "createStepKey" || method == "signWithStepKey" ||
            method == "deleteStepKey" || method == "confirmDevice" ||
            method == "biometryKind"

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        when (call.method) {
            "biometryKind" -> result.success(biometryKind())
            "confirmDevice" -> confirmDevice(args?.get("reason") as? String, result)
            "createStepKey" -> createStepKey(args?.get("alias") as? String, result)
            "deleteStepKey" -> deleteStepKey(args?.get("alias") as? String, result)
            "signWithStepKey" -> signWithStepKey(
                args?.get("alias") as? String,
                args?.get("data") as? String,
                args?.get("reason") as? String,
                result
            )
            else -> result.notImplemented()
        }
    }

    private fun keyguard() = activity.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager

    private fun deviceSecure(): Boolean = keyguard()?.isDeviceSecure == true

    private fun title(reason: String?) = reason?.takeIf { it.isNotBlank() } ?: "Xác nhận để dùng IDE"

    private fun errorToResult(code: Int): String = when (code) {
        BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
        BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
        ERROR_NEGATIVE_BUTTON -> "cancelled"
        BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS,
        BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL -> "notEnrolled"
        else -> "unavailable"
    }

    // ---- khoá xác nhận P-256 ----

    /** Xoá khoá xác nhận (gắn lại thành công thì xoá khoá cũ, gắn hỏng thì xoá khoá mới). */
    private fun deleteStepKey(alias: String?, result: MethodChannel.Result) {
        if (alias.isNullOrBlank()) {
            result.error("unavailable", "alias required", null)
            return
        }
        try {
            val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            if (store.containsAlias(alias)) store.deleteEntry(alias)
            result.success(null)
        } catch (e: Exception) {
            result.error("unavailable", e.javaClass.simpleName, null)
        }
    }

    private fun createStepKey(alias: String?, result: MethodChannel.Result) {
        if (alias.isNullOrBlank()) {
            result.error("unavailable", "alias required", null)
            return
        }
        // Ký cần BiometricPrompt (API 28+): máy cũ hơn không gắn được IDE.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.error("unsupported", "android < 9", null)
            return
        }
        if (!deviceSecure()) {
            result.error("notEnrolled", "no secure lock screen", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val manager = activity.getSystemService(BiometricManager::class.java)
            when (manager?.canAuthenticate(STEP_AUTHENTICATORS)) {
                BiometricManager.BIOMETRIC_SUCCESS -> Unit
                BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> {
                    result.error("biometricRequired", "no strong biometric enrolled", null)
                    return
                }
                BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE -> {
                    result.error("unsupported", "no strong biometric hardware", null)
                    return
                }
                else -> {
                    result.error("unavailable", "biometric not ready", null)
                    return
                }
            }
        }
        try {
            val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            if (store.containsAlias(alias)) store.deleteEntry(alias)
            val pair = try {
                // StrongBox trước; máy không có (hoặc từ chối) thì lùi về TEE.
                try {
                    generateStepKey(alias, strongBox = true)
                } catch (e: StrongBoxUnavailableException) {
                    if (store.containsAlias(alias)) store.deleteEntry(alias)
                    generateStepKey(alias, strongBox = false)
                }
            } catch (e: Exception) {
                // Máy chưa đăng ký sinh trắc học: Keystore từ chối tạo khoá gắn sinh trắc
                // (InvalidAlgorithmParameterException / IllegalStateException).
                if (e is java.security.InvalidAlgorithmParameterException || e is IllegalStateException) {
                    result.error("biometricRequired", "no biometric enrolled", null)
                    return
                }
                throw e
            }
            // Khoá phải nằm trong phần cứng an toàn và đúng chính sách; không thì xoá, báo lỗi.
            if (!keyMeetsPolicy(pair.private as PrivateKey)) {
                store.deleteEntry(alias)
                result.error("unsupported", "key not in secure hardware", null)
                return
            }
            // `encoded` của khoá công khai là SubjectPublicKeyInfo DER.
            result.success(Base64.encodeToString(pair.public.encoded, Base64.NO_WRAP))
        } catch (e: Exception) {
            result.error("unavailable", e.javaClass.simpleName, null)
        }
    }

    private fun generateStepKey(alias: String, strongBox: Boolean): KeyPair {
        val builder = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(true)
            // Thêm / xoá sinh trắc học: khoá mất hiệu lực, phải gắn lại.
            .setInvalidatedByBiometricEnrollment(true)
            .setIsStrongBoxBacked(strongBox)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Hỏi mỗi lần ký (thời hạn 0), chỉ sinh trắc học mức mạnh, không nhận mật mã máy.
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        }
        // API 28–29: không đặt thời hạn xác thực thì khoá chỉ mở bằng sinh trắc học qua
        // CryptoObject, mỗi lần ký.
        val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYSTORE)
        generator.initialize(builder.build())
        return generator.generateKeyPair()
    }

    /** Khoá nằm trong phần cứng an toàn (TEE / StrongBox), ký mỗi lần phải xác thực, mất hiệu lực khi
     *  đổi sinh trắc học. Khoá tạo bởi bản cũ (nhận mật mã máy) cũng không đạt. */
    private fun keyMeetsPolicy(key: PrivateKey): Boolean {
        val info = try {
            KeyFactory.getInstance(key.algorithm, KEYSTORE).getKeySpec(key, KeyInfo::class.java)
        } catch (e: Exception) {
            return false
        }
        val secureHardware = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            info.securityLevel == KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT ||
                info.securityLevel == KeyProperties.SECURITY_LEVEL_STRONGBOX
        } else {
            @Suppress("DEPRECATION")
            info.isInsideSecureHardware
        }
        if (!secureHardware || !info.isUserAuthenticationRequired) return false
        if (!info.isInvalidatedByBiometricEnrollment) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (info.userAuthenticationType != KeyProperties.AUTH_BIOMETRIC_STRONG) return false
            if (info.userAuthenticationValidityDurationSeconds > 0) return false
        } else {
            @Suppress("DEPRECATION")
            if (info.userAuthenticationValidityDurationSeconds > 0) return false
        }
        return true
    }

    private fun signWithStepKey(
        alias: String?,
        dataBase64: String?,
        reason: String?,
        result: MethodChannel.Result
    ) {
        if (alias.isNullOrBlank() || dataBase64 == null) {
            result.error("unavailable", "alias and data required", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.error("unsupported", "android < 9", null)
            return
        }
        val data = try {
            Base64.decode(dataBase64, Base64.DEFAULT)
        } catch (e: IllegalArgumentException) {
            result.error("unavailable", "bad data", null)
            return
        }
        val signature = try {
            val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            val key = store.getKey(alias, null) as? PrivateKey
            if (key == null) {
                result.error("key_missing", "no key", null)
                return
            }
            // Khoá cũ (nhận cả mật mã máy, không mất hiệu lực khi đổi sinh trắc): coi như
            // đã mất hiệu lực, phải gắn lại.
            if (!keyMeetsPolicy(key)) {
                result.error("key_invalid", "key policy outdated", null)
                return
            }
            Signature.getInstance("SHA256withECDSA").apply { initSign(key) }
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error("key_invalid", "key invalidated", null)
            return
        } catch (e: Exception) {
            result.error("unavailable", e.javaClass.simpleName, null)
            return
        }
        val completed = AtomicBoolean(false)
        val fail: (String) -> Unit = { code ->
            if (completed.compareAndSet(false, true)) result.error(code, code, null)
        }
        val builder = BiometricPrompt.Builder(activity).setTitle(title(reason))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setAllowedAuthenticators(STEP_AUTHENTICATORS)
        }
        // Không nhận mật mã máy nên hộp cần nút Huỷ riêng.
        builder.setNegativeButton("Huỷ", activity.mainExecutor) { _, _ -> fail("cancelled") }
        builder.build().authenticate(
            BiometricPrompt.CryptoObject(signature),
            CancellationSignal(),
            activity.mainExecutor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                    try {
                        val sig = r.cryptoObject?.signature
                        if (sig == null) {
                            fail("unavailable")
                            return
                        }
                        sig.update(data)
                        val der = sig.sign()
                        if (completed.compareAndSet(false, true)) {
                            result.success(Base64.encodeToString(der, Base64.NO_WRAP))
                        }
                    } catch (e: Exception) {
                        fail("unavailable")
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    fail(
                        when (errorToResult(errorCode)) {
                            "cancelled" -> "cancelled"
                            "notEnrolled" -> "notEnrolled"
                            else -> "unavailable"
                        }
                    )
                }
            }
        )
    }

    // ---- xác nhận chủ máy trước khi hiện IDE ----

    /** Màn mã mở máy (đường KeyguardManager) đang chờ kết quả; lượt mới thì huỷ lượt cũ. */
    private var pendingConfirm: ((String) -> Unit)? = null

    /** Hộp BiometricPrompt đang mở; lượt mới thì đóng hộp cũ. */
    private var confirmSignal: CancellationSignal? = null

    /**
     * Hỏi vân tay / khuôn mặt, cho dùng mã mở máy thay thế. Trả về chuỗi:
     * `ok`, `cancelled`, `noLock` (máy chưa đặt khoá màn hình), `unavailable`.
     * Không gắn khoá mật mã: chỉ chặn người cầm máy đã mở khoá vào thẳng IDE.
     */
    private fun confirmDevice(reason: String?, result: MethodChannel.Result) {
        pendingConfirm?.invoke("cancelled")
        pendingConfirm = null
        confirmSignal?.cancel()
        confirmSignal = null
        if (!deviceSecure()) {
            result.success("noLock")
            return
        }
        val completed = AtomicBoolean(false)
        val finish: (String) -> Unit = { value ->
            if (completed.compareAndSet(false, true)) result.success(value)
        }
        if (useKeyguardForConfirm()) {
            confirmWithKeyguard(reason, finish)
            return
        }
        // Mở khoá bằng khuôn mặt thì vào luôn, không bắt bấm thêm nút "Xác nhận"
        // (như mở khoá màn hình). Tới đây luôn là Android 10+ (máy cũ hơn đi
        // màn mã của hệ thống ở trên).
        val builder = BiometricPrompt.Builder(activity)
            .setTitle(title(reason))
            .setConfirmationRequired(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Không ký gì nên nhận cả khuôn mặt mức thường (nhiều máy chỉ có mức này).
            builder.setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_WEAK or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            )
        } else {
            @Suppress("DEPRECATION")
            builder.setDeviceCredentialAllowed(true)
        }
        val signal = CancellationSignal()
        confirmSignal = signal
        try {
            builder.build().authenticate(
                signal,
                activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                        if (confirmSignal === signal) confirmSignal = null
                        finish("ok")
                    }

                    // Quét sai một lần (onAuthenticationFailed, không ghi đè) thì hộp vẫn mở cho thử
                    // lại. Hàm dưới chỉ chạy khi hộp đóng hẳn: huỷ, hết giờ, khoá vì sai nhiều lần.
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        if (confirmSignal === signal) confirmSignal = null
                        finish(
                            when (errorCode) {
                                BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                                BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
                                BiometricPrompt.BIOMETRIC_ERROR_TIMEOUT,
                                ERROR_NEGATIVE_BUTTON -> "cancelled"
                                // Đã kiểm có khoá màn hình ở trên: lỗi khác không phải "chưa đặt khoá".
                                else -> "unavailable"
                            }
                        )
                    }
                }
            )
        } catch (e: Exception) {
            if (confirmSignal === signal) confirmSignal = null
            finish("unavailable")
        }
    }

    /**
     * Loại sinh trắc hộp [confirmDevice] sẽ hỏi (chỉ để vẽ nút): `fingerprint`, `face`
     * (máy không có cảm biến vân tay) hoặc `none` (chưa đăng ký / đi màn mã của hệ thống).
     */
    private fun biometryKind(): String = try {
        val enrolled = when {
            !deviceSecure() || useKeyguardForConfirm() -> false
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                activity.getSystemService(BiometricManager::class.java)
                    ?.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK) ==
                    BiometricManager.BIOMETRIC_SUCCESS
            // Android 10 có sinh trắc (useKeyguardForConfirm đã kiểm).
            else -> true
        }
        val pm = activity.packageManager
        when {
            !enrolled -> "none"
            pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT) -> "fingerprint"
            pm.hasSystemFeature(PackageManager.FEATURE_FACE) -> "face"
            else -> "fingerprint"
        }
    } catch (e: Exception) {
        "none"
    }

    /**
     * Android 7–9: BiometricPrompt chưa nhận mã mở máy. Android 10: hộp gộp sinh trắc + mã
     * hỏng trên máy không có / chưa đăng ký sinh trắc, nên dùng màn mã của hệ thống.
     */
    private fun useKeyguardForConfirm(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) return false
        @Suppress("DEPRECATION")
        val status = activity.getSystemService(BiometricManager::class.java)?.canAuthenticate()
        return status != BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun confirmWithKeyguard(reason: String?, finish: (String) -> Unit) {
        @Suppress("DEPRECATION")
        val intent = keyguard()?.createConfirmDeviceCredentialIntent(title(reason), null)
        if (intent == null) {
            finish("noLock")
            return
        }
        pendingConfirm = finish
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, CONFIRM_REQUEST)
        } catch (e: Exception) {
            pendingConfirm = null
            finish("unavailable")
        }
    }

    /** Kết quả màn mã mở máy (đường KeyguardManager); trả true nếu là mã yêu cầu của lượt xác nhận. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != CONFIRM_REQUEST) return false
        val finish = pendingConfirm ?: return true
        pendingConfirm = null
        finish(if (resultCode == Activity.RESULT_OK) "ok" else "cancelled")
        return true
    }
}
