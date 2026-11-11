package vn.rentcam.rentcam

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.PublicKey
import java.security.Signature
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private var vnptPortrait: VnptPortraitChannel? = null
    private var notifications: SnapLeaseNotificationChannel? = null
    private val CHANNEL = "vn.rentcam.rentcam/crypto"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        notifications = SnapLeaseNotificationChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        vnptPortrait = VnptPortraitChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "generateKeyPair" -> {
                    val alias = call.argument<String>("alias")
                    if (alias != null) {
                        try {
                            val publicKey = generateKeyPair(alias)
                            result.success(publicKey)
                        } catch (e: Exception) {
                            result.error("KEY_GEN_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGUMENT", "Alias is null", null)
                    }
                }
                "signData" -> {
                    val alias = call.argument<String>("alias")
                    val data = call.argument<String>("data")
                    if (alias != null && data != null) {
                        try {
                            val signature = signData(alias, data)
                            result.success(signature)
                        } catch (e: Exception) {
                            result.error("SIGN_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGUMENT", "Alias or data is null", null)
                    }
                }
                "verifySignature" -> {
                    val alias = call.argument<String>("alias")
                    val data = call.argument<String>("data")
                    val signature = call.argument<String>("signature")
                    if (alias != null && data != null && signature != null) {
                        try {
                            val isValid = verifySignature(alias, data, signature)
                            result.success(isValid)
                        } catch (e: Exception) {
                            result.error("VERIFY_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGUMENT", "Alias, data, or signature is null", null)
                    }
                }
                "encryptSession", "decryptSession" -> {
                    val data = call.argument<String>("data")
                    if (data == null) {
                        result.error("INVALID_ARGUMENT", "Missing session data", null)
                    } else {
                        try {
                            result.success(
                                if (call.method == "encryptSession") encryptSession(data)
                                else decryptSession(data)
                            )
                        } catch (_: Exception) {
                            result.error("SESSION_STORAGE_ERROR", "Session storage unavailable", null)
                        }
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (vnptPortrait?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun sessionKey(create: Boolean): SecretKey {
        // Separate from the RSA keys used for contract signing.
        val alias = "snaplease_session_aes_v1"
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (keyStore.containsAlias(alias)) return keyStore.getKey(alias, null) as SecretKey
        check(create) { "Session key unavailable" }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    private fun encryptSession(data: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, sessionKey(create = true))
        val encrypted = cipher.doFinal(data.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" +
            Base64.encodeToString(encrypted, Base64.NO_WRAP)
    }

    private fun decryptSession(data: String): String {
        val parts = data.split(':')
        require(parts.size == 2)
        val iv = Base64.decode(parts[0], Base64.NO_WRAP)
        require(iv.size == 12)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, sessionKey(create = false), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(Base64.decode(parts[1], Base64.NO_WRAP)), Charsets.UTF_8)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (vnptPortrait?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        notifications?.close()
        notifications = null
        vnptPortrait?.close()
        vnptPortrait = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun generateKeyPair(alias: String): String {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)

        if (!keyStore.containsAlias(alias)) {
            val keyPairGenerator = KeyPairGenerator.getInstance(
                KeyProperties.KEY_ALGORITHM_RSA, "AndroidKeyStore"
            )
            val parameterSpec = KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY
            )
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setSignaturePaddings(KeyProperties.SIGNATURE_PADDING_RSA_PKCS1)
                .build()
            keyPairGenerator.initialize(parameterSpec)
            keyPairGenerator.generateKeyPair()
        }

        val publicKey = keyStore.getCertificate(alias).publicKey
        return Base64.encodeToString(publicKey.encoded, Base64.NO_WRAP)
    }

    private fun signData(alias: String, data: String): String {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        val privateKey = keyStore.getKey(alias, null) as PrivateKey

        val signature = Signature.getInstance("SHA256withRSA")
        signature.initSign(privateKey)
        signature.update(data.toByteArray(Charsets.UTF_8))
        val signatureBytes = signature.sign()
        
        return Base64.encodeToString(signatureBytes, Base64.NO_WRAP)
    }

    private fun verifySignature(alias: String, data: String, signatureStr: String): Boolean {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        val publicKey = keyStore.getCertificate(alias)?.publicKey 
            ?: throw Exception("Public key not found for alias: $alias")

        val signature = Signature.getInstance("SHA256withRSA")
        signature.initVerify(publicKey)
        signature.update(data.toByteArray(Charsets.UTF_8))
        
        val signatureBytes = Base64.decode(signatureStr, Base64.NO_WRAP)
        return signature.verify(signatureBytes)
    }
}
