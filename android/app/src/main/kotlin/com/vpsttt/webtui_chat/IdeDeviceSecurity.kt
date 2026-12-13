package com.vpsttt.webtui_chat

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Base64
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Khoá xác nhận cho VPSTTT IDE (kênh `webtui/biometric`):
 *  - createStepKey / signWithStepKey / deleteStepKey: khoá xác nhận P-256 trong phần cứng an toàn (StrongBox,
 *    không có thì TEE), mỗi lần ký phải xác nhận bằng sinh trắc học mức mạnh (không nhận mật
 *    mã máy); thêm / xoá sinh trắc học thì khoá mất hiệu lực (`key_invalid`).
 *  - armStepKey: cổng mở IDE khi đã có khoá; một lần quét dùng cho cả cổng lẫn lần ký ngay sau.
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
        // Lần quét ở cổng mở IDE chỉ dùng được cho một lần ký trong thời gian này.
        private const val ARMED_TTL_MS = 60_000L
        private const val TAG = "VpstttIdeKey"
        // Keystore (nhất là StrongBox) có thể mất vài giây: không chạy ở luồng giao diện (đơ / đen
        // màn lúc hộp sinh trắc mở). Một luồng: tạo / ký / xoá của kênh `webtui/biometric` chạy đúng
        // thứ tự gọi (kênh `webtui/ide_web_keys` có luồng riêng; Dart chờ xong mới gọi tiếp).
        private val worker: ExecutorService = Executors.newSingleThreadExecutor { task ->
            Thread(task, "ide-step-key").apply { isDaemon = true }
        }
    }

    private val main = Handler(Looper.getMainLooper())

    /**
     * Chạy [work] (Keystore) ở luồng nền rồi gọi [done] ở luồng giao diện, nơi giữ mọi trạng thái của
     * lớp này và trả kết quả cho Flutter. `null` = lỗi không lường trước (không bao giờ bỏ lửng lời gọi).
     * Ghi thời gian chờ + chạy vào logcat (không ghi alias / dữ liệu) để đo trên máy thật.
     */
    private fun <T> offMain(label: String, work: () -> T, done: (T?) -> Unit) {
        val started = SystemClock.elapsedRealtime()
        worker.execute {
            val value = try {
                work()
            } catch (e: Throwable) {
                Log.w(TAG, "$label: ${e.javaClass.simpleName}")
                null
            }
            Log.i(TAG, "$label: ${SystemClock.elapsedRealtime() - started} ms")
            main.post { done(value) }
        }
    }

    /** Kết quả việc Keystore ở luồng nền. */
    private sealed class Prep {
        /** Phép ký đã mở, chờ xác thực sinh trắc. */
        class Ready(val signature: Signature) : Prep()
        /** Khoá vừa tạo đạt chính sách; khoá công khai SubjectPublicKeyInfo DER, base64. */
        class Created(val publicKey: String) : Prep()
        class Failed(val code: String, val message: String) : Prep()
    }

    /** Luồng nền: nạp khoá [alias], kiểm chính sách, mở phép ký (chưa xác thực). */
    private fun prepareSignature(alias: String): Prep = try {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        val key = store.getKey(alias, null) as? PrivateKey
        if (key == null) {
            Prep.Failed("key_missing", "no key")
        } else {
            // Khoá cũ (nhận cả mật mã máy, không mất hiệu lực khi đổi sinh trắc): coi như
            // đã mất hiệu lực, phải gắn lại.
            when (keyMeetsPolicy(key)) {
                true -> Prep.Ready(Signature.getInstance("SHA256withECDSA").apply { initSign(key) })
                false -> Prep.Failed("key_invalid", "key policy outdated")
                null -> Prep.Failed("unavailable", "key info unreadable")
            }
        }
    } catch (e: KeyPermanentlyInvalidatedException) {
        Prep.Failed("key_invalid", "key invalidated")
    } catch (e: Exception) {
        Prep.Failed("unavailable", e.javaClass.simpleName)
    }

    /** Activity đã đóng: không mở được hộp sinh trắc. */
    private fun activityGone() = activity.isFinishing || activity.isDestroyed

    /** Phép ký đã được xác thực ở cổng mở IDE ([armStepKey]), chờ lần ký đầu của trang. */
    private class Armed(val alias: String, val signature: Signature, val at: Long)

    private var armed: Armed? = null

    /** Đổi mỗi lần bỏ phép ký đang giữ: lượt quét cũ về muộn không được giữ phép ký. */
    private var armRun = 0

    /** Bỏ phép ký đang giữ và mọi lượt quét đang chờ (tạo / xoá khoá, hỏi lượt khác). */
    private fun disarm() {
        armed = null
        armRun++
    }

    /** Lấy (và bỏ) phép ký đã xác thực của [alias] nếu còn hạn; một lần dùng. */
    private fun takeArmed(alias: String): Signature? {
        val current = armed ?: return null
        armed = null
        val age = SystemClock.elapsedRealtime() - current.at
        if (current.alias != alias || age < 0 || age > ARMED_TTL_MS) return null
        return current.signature
    }

    fun handles(method: String) =
        method == "createStepKey" || method == "signWithStepKey" ||
            method == "deleteStepKey" || method == "confirmDevice" ||
            method == "biometryKind" || method == "armStepKey"

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        when (call.method) {
            "biometryKind" -> result.success(biometryKind())
            "confirmDevice" -> confirmDevice(
                args?.get("reason") as? String,
                args?.get("credentialOnly") == true,
                result
            )
            "armStepKey" -> armStepKey(
                args?.get("alias") as? String,
                args?.get("reason") as? String,
                result
            )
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
        disarm()
        offMain("deleteStepKey", {
            try {
                val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
                if (store.containsAlias(alias)) store.deleteEntry(alias)
                ""
            } catch (e: Exception) {
                e.javaClass.simpleName
            }
        }) { failure ->
            when (failure) {
                "" -> result.success(null)
                null -> result.error("unavailable", "unexpected", null)
                else -> result.error("unavailable", failure, null)
            }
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
        // Gắn lại cùng tên: phép ký đang giữ thuộc khoá cũ.
        disarm()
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
        offMain("createStepKey", { generateChecked(alias) }) { created ->
            when (created) {
                is Prep.Created -> result.success(created.publicKey)
                is Prep.Failed -> result.error(created.code, created.message, null)
                else -> result.error("unavailable", "unexpected", null)
            }
        }
    }

    /** Luồng nền: tạo khoá [alias] (StrongBox trước, không có thì TEE) rồi kiểm chính sách. */
    private fun generateChecked(alias: String): Prep {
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
                    return Prep.Failed("biometricRequired", "no biometric enrolled")
                }
                throw e
            }
            // Khoá phải nằm trong phần cứng an toàn và đúng chính sách; không thì xoá, báo lỗi.
            return when (keyMeetsPolicy(pair.private as PrivateKey)) {
                // `encoded` của khoá công khai là SubjectPublicKeyInfo DER.
                true -> Prep.Created(Base64.encodeToString(pair.public.encoded, Base64.NO_WRAP))
                false -> {
                    store.deleteEntry(alias)
                    Prep.Failed("unsupported", "key not in secure hardware")
                }
                // Không đọc được thông tin khoá (Keystore trục trặc): xoá khoá vừa tạo, báo
                // lỗi tạm để thử lại, không kết luận "máy không hỗ trợ".
                null -> {
                    store.deleteEntry(alias)
                    Prep.Failed("unavailable", "key info unreadable")
                }
            }
        } catch (e: Exception) {
            return Prep.Failed("unavailable", e.javaClass.simpleName)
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
     *  đổi sinh trắc học. Khoá tạo bởi bản cũ (nhận mật mã máy) cũng không đạt.
     *  `null`: không đọc được thông tin khoá (Keystore trục trặc chốc lát). Khi đó báo lỗi tạm,
     *  KHÔNG báo `key_invalid`: trang IDE sẽ bỏ khoá còn tốt và bắt đăng nhập lại bằng mật khẩu. */
    private fun keyMeetsPolicy(key: PrivateKey): Boolean? {
        val info = try {
            KeyFactory.getInstance(key.algorithm, KEYSTORE).getKeySpec(key, KeyInfo::class.java)
        } catch (e: Exception) {
            return null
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
        // Vừa quét ở cổng mở IDE bằng chính khoá này: ký luôn, không hỏi lần hai.
        // Phép ký hỏng (Keystore đã bỏ) thì hỏi như thường.
        val ready = takeArmed(alias)
        if (ready == null) {
            promptSign(alias, data, reason, result)
            return
        }
        offMain("signWithStepKey: ký bằng lần quét ở cổng", { finishSign(ready, data) }) { der ->
            if (der != null) result.success(der) else promptSign(alias, data, reason, result)
        }
    }

    /** Luồng nền: ký [data] bằng phép ký đã xác thực; `null` = không ký được. */
    private fun finishSign(signature: Signature, data: ByteArray): String? = try {
        signature.update(data)
        Base64.encodeToString(signature.sign(), Base64.NO_WRAP)
    } catch (e: Exception) {
        null
    }

    /** Nạp khoá ở luồng nền, hỏi sinh trắc mức mạnh ở luồng giao diện, ký ở luồng nền. */
    private fun promptSign(alias: String, data: ByteArray, reason: String?, result: MethodChannel.Result) {
        offMain("signWithStepKey: nạp khoá", { prepareSignature(alias) }) { prep ->
            when (prep) {
                is Prep.Ready -> showSignPrompt(prep.signature, data, reason, result)
                is Prep.Failed -> result.error(prep.code, prep.message, null)
                else -> result.error("unavailable", "unexpected", null)
            }
        }
    }

    private fun showSignPrompt(
        signature: Signature,
        data: ByteArray,
        reason: String?,
        result: MethodChannel.Result
    ) {
        val completed = AtomicBoolean(false)
        val fail: (String) -> Unit = { code ->
            if (completed.compareAndSet(false, true)) result.error(code, code, null)
        }
        // Màn đã đóng trong lúc nạp khoá: không còn chỗ hiện hộp.
        if (activityGone()) {
            fail("unavailable")
            return
        }
        try {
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
                        val sig = r.cryptoObject?.signature
                        if (sig == null) {
                            fail("unavailable")
                            return
                        }
                        offMain("signWithStepKey: ký", { finishSign(sig, data) }) { der ->
                            if (der == null) {
                                fail("unavailable")
                            } else if (completed.compareAndSet(false, true)) {
                                result.success(der)
                            }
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
        } catch (e: Exception) {
            fail("unavailable")
        }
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
     * [credentialOnly]: chỉ nhận mã mở máy (mở lại sinh trắc mạnh đang tạm khoá vì sai nhiều
     * lần; khuôn mặt mức thường qua được hộp nhưng không mở lại vân tay).
     */
    private fun confirmDevice(reason: String?, credentialOnly: Boolean, result: MethodChannel.Result) {
        disarm()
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
        // Màn khoá của hệ thống chỉ hỏi mã; Android 10 không có hộp BiometricPrompt chỉ-mã.
        if (useKeyguardForConfirm() ||
            (credentialOnly && Build.VERSION.SDK_INT < Build.VERSION_CODES.R)
        ) {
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
                if (credentialOnly) {
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
                } else {
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                }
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
     * Cổng mở IDE khi máy đã có khoá xác nhận [alias]: hỏi sinh trắc mức mạnh qua chính khoá này
     * (không nhận mã mở máy). Quét xong thì giữ phép ký đã xác thực cho đúng một lần ký trong
     * [ARMED_TTL_MS] (lần ký đầu của trang IDE không hỏi lại). Trả về chuỗi: `ok`, `cancelled`,
     * `key_missing`, `key_invalid` (đã thêm / xoá sinh trắc học), `locked` (khoá tạm vì sai
     * nhiều lần), `unavailable` (máy lỗi...).
     */
    private fun armStepKey(alias: String?, reason: String?, result: MethodChannel.Result) {
        disarm()
        val run = armRun
        pendingConfirm?.invoke("cancelled")
        pendingConfirm = null
        confirmSignal?.cancel()
        confirmSignal = null
        if (alias.isNullOrBlank() || Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success("unavailable")
            return
        }
        offMain("armStepKey: nạp khoá", { prepareSignature(alias) }) { prep ->
            when {
                // Lượt khác (hỏi lượt mới, xác nhận chủ máy, tạo / xoá khoá) đã thay lượt này
                // trong lúc nạp khoá: không mở hộp nữa.
                run != armRun -> result.success("cancelled")
                prep is Prep.Ready -> showArmPrompt(alias, reason, run, prep.signature, result)
                // key_missing / key_invalid / unavailable như trước.
                prep is Prep.Failed -> result.success(prep.code)
                else -> result.success("unavailable")
            }
        }
    }

    private fun showArmPrompt(
        alias: String,
        reason: String?,
        run: Int,
        signature: Signature,
        result: MethodChannel.Result
    ) {
        if (activityGone()) {
            result.success("unavailable")
            return
        }
        val completed = AtomicBoolean(false)
        val signal = CancellationSignal()
        confirmSignal = signal
        val finish: (String) -> Unit = { value ->
            if (confirmSignal === signal) confirmSignal = null
            if (completed.compareAndSet(false, true)) result.success(value)
        }
        try {
            val builder = BiometricPrompt.Builder(activity).setTitle(title(reason))
            // Android 9 chưa có hàm này.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setConfirmationRequired(false)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(STEP_AUTHENTICATORS)
            }
            // Không nhận mật mã máy nên hộp cần nút Huỷ riêng.
            builder.setNegativeButton("Huỷ", activity.mainExecutor) { _, _ ->
                signal.cancel()
                finish("cancelled")
            }
            builder.build().authenticate(
                BiometricPrompt.CryptoObject(signature),
                signal,
                activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                        if (confirmSignal === signal) confirmSignal = null
                        val sig = r.cryptoObject?.signature
                        if (sig == null) {
                            finish("unavailable")
                            return
                        }
                        // Chỉ giữ phép ký khi lượt này còn hiệu lực (chưa bị huỷ / thay).
                        if (completed.compareAndSet(false, true)) {
                            if (run == armRun) {
                                armed = Armed(alias, sig, SystemClock.elapsedRealtime())
                                result.success("ok")
                            } else {
                                result.success("cancelled")
                            }
                        }
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        finish(
                            when (errorCode) {
                                BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                                BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
                                BiometricPrompt.BIOMETRIC_ERROR_TIMEOUT,
                                ERROR_NEGATIVE_BUTTON -> "cancelled"
                                // Khoá vì sai nhiều lần: app hỏi mã mở máy để mở lại sinh trắc.
                                BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT,
                                BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT_PERMANENT -> "locked"
                                // Chưa đăng ký sinh trắc, lỗi máy.
                                else -> "unavailable"
                            }
                        )
                    }
                }
            )
        } catch (e: Exception) {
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
