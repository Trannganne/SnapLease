package vn.rentcam.rentcam

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import com.vnptit.idg.sdk.activity.VnptPortraitActivity
import com.vnptit.idg.sdk.utils.KeyIntentConstants as Input
import com.vnptit.idg.sdk.utils.KeyResultConstants as Output
import com.vnptit.idg.sdk.utils.SDKEnum
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.json.JSONObject

/** Never logs credentials, URLs, biometric data or raw SDK responses. */
class VnptPortraitChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "vn.rentcam.rentcam/vnpt_portrait")
    private var pending: MethodChannel.Result? = null
    private var launchIntent: Intent? = null
    private var verifying = false
    private var startedAt = 0L

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "capturePortrait" && call.method != "verifyPortrait") {
            result.notImplemented()
            return
        }
        if (pending != null) {
            result.error("SDK_BUSY", "Đang có một lượt camera VNPT.", null)
            return
        }
        // Only app-session auth is supported. VNPT's credential trio is forbidden.
        val forbidden = setOf("tokenid", "tokenkey", "accesstoken", "token_id", "token_key", "access_token")
        if ((call.arguments as? Map<*, *>)?.keys?.any { it.toString().lowercase() in forbidden } == true) {
            result.error("PROVIDER_CREDENTIALS_FORBIDDEN", "Không truyền credential VNPT vào ứng dụng.", null)
            return
        }
        val intent = Intent(activity, VnptPortraitActivity::class.java).apply {
            putExtra(Input.VERSION_SDK, SDKEnum.VersionSDKEnum.ADVANCED.value)
            putExtra(Input.MODE_VERSION_FACE_OVAL, SDKEnum.ModeVersionFaceOval.FACE_FULL.value)
            putExtra(Input.CAMERA_POSITION_FOR_PORTRAIT, SDKEnum.CameraTypeEnum.FRONT.value)
            putExtra(Input.LANGUAGE_SDK, SDKEnum.LanguageEnum.VIETNAMESE.value)
            putExtra(Input.IS_SHOW_TUTORIAL, true)
            putExtra(Input.IS_ENABLE_GOT_IT, true)
            putExtra(Input.IS_RECORD_VIDEO_FACE, false)
            putExtra(Input.IS_ENABLE_FACE_LOG, false)
            putExtra(Input.TITLE_COLOR_MAIN, 0xFF1D39C4.toInt())
            putExtra(Input.BACKGROUND_COLOR_ACTIVE_BUTTON, 0xFF1D39C4.toInt())
            putExtra(Input.BACKGROUND_COLOR_BORDER_CAPTURE_FACE, 0xFF1D39C4.toInt())
            putExtra(Input.IS_TURN_OFF_CALL_SERVICE, true)
            putExtra(Input.IS_ENABLE_COMPARE, false)
            putExtra(Input.CHECK_LIVENESS_FACE, SDKEnum.ModeCheckLiveNessFace.NONE.value)
        }
        verifying = call.method == "verifyPortrait"
        if (verifying && !configureGateway(call, intent)) {
            result.error("SDK_SESSION_REQUIRED", "Chưa có phiên proxy SDK an toàn từ máy chủ.", null)
            return
        }
        pending = result
        launchIntent = intent
        startedAt = System.currentTimeMillis()
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
        } else launch()
    }

    /** SDK gateway parameters, not a new HTTP API/DTO. A broker is still required. */
    private fun configureGateway(call: MethodCall, intent: Intent): Boolean {
        if (call.argument<Boolean>("consent") != true) return false
        val origin = call.argument<String>("backendBaseUrl")?.let(Uri::parse) ?: return false
        if (origin.scheme != "https" || origin.host.isNullOrBlank() || origin.userInfo != null ||
            origin.query != null || origin.fragment != null || origin.host!!.endsWith("vnpt.vn", true)) return false
        val authorization = call.argument<String>("sessionAuthorization") ?: return false
        val expiresAt = call.argument<Number>("expiresAtEpochMs")?.toLong() ?: return false
        if (!authorization.startsWith("Bearer ") || authorization.length !in 8..8192 ||
            authorization.any { it.isWhitespace() && it != ' ' } ||
            expiresAt - System.currentTimeMillis() !in 1..900_000) return false
        val hash = call.argument<String>("comparisonImageHash")?.takeIf { it.isNotBlank() } ?: return false
        val client = call.argument<String>("clientSession")?.takeIf { it.isNotBlank() } ?: return false
        val challenge = call.argument<String>("challengeCode")?.takeIf { it.isNotBlank() } ?: return false
        val urls = call.argument<Map<String, String>>("gatewayUrls") ?: return false
        val keys = mapOf("upload" to Input.URL_UPLOAD_IMAGE, "compare" to Input.URL_COMPARE,
            "liveness" to Input.URL_LIVENESS_FACE, "maskedFace" to Input.URL_CHECK_MASKED_FACE,
            "log" to Input.URL_LOG_SDK)
        for ((key, sdkKey) in keys) {
            val raw = urls[key] ?: return false
            val uri = Uri.parse(raw)
            if (uri.scheme != "https" || uri.host != origin.host || uri.port != origin.port ||
                uri.userInfo != null || uri.query != null || uri.fragment != null) return false
            intent.putExtra(sdkKey, raw)
        }
        intent.putExtra(Input.CHANGE_BASE_URL, "${origin.scheme}://${origin.encodedAuthority}/")
        intent.putExtra(Input.ACCESS_TOKEN, authorization)
        intent.putExtra(Input.INPUT_CLIENT_SESSION, client)
        intent.putExtra(Input.CHALLENGE_CODE, challenge)
        intent.putExtra(Input.HASH_IMAGE_COMPARE, hash)
        intent.putExtra(Input.IS_ENABLE_COMPARE, true)
        intent.putExtra(Input.IS_CHECK_MASKED_FACE, true)
        intent.putExtra(Input.CHECK_LIVENESS_FACE, SDKEnum.ModeCheckLiveNessFace.iBETA.value)
        intent.putExtra(Input.IS_TURN_OFF_CALL_SERVICE, false)
        return true
    }

    private fun launch() {
        val intent = launchIntent ?: return
        launchIntent = null
        try { activity.startActivityForResult(intent, ACTIVITY_REQUEST) }
        catch (_: Exception) { fail("SDK_LAUNCH_FAILED", "Không thể mở VNPT Portrait SDK.") }
    }

    fun onRequestPermissionsResult(code: Int, results: IntArray): Boolean {
        if (code != PERMISSION_REQUEST) return false
        if (results.isNotEmpty() && results[0] == PackageManager.PERMISSION_GRANTED) launch()
        else fail("CAMERA_ACCESS_DENIED", "Vui lòng cấp quyền Camera trong Cài đặt ứng dụng.")
        return true
    }

    fun onActivityResult(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != ACTIVITY_REQUEST) return false
        val callback = pending
        pending = null
        launchIntent = null
        try {
            // RESULT_OK can also mean interruption. Only LAST_STEP=Done is complete.
            if (resultCode != Activity.RESULT_OK || data == null ||
                data.getStringExtra(Output.LAST_STEP) != SDKEnum.LastStepEnum.Done.value) {
                callback?.success(null)
                return true
            }
            if (!data.getStringExtra(Output.NETWORK_PROBLEM).isNullOrBlank() ||
                !data.getStringArrayListExtra(Output.ERROR_CLIENT).isNullOrEmpty() ||
                !data.getStringExtra(Output.ERROR_SDK).isNullOrBlank()) {
                callback?.error("SDK_RESULT_UNCERTAIN", "SDK chưa xác nhận được kết quả. Không tự gửi lại.", null)
                return true
            }
            val path = data.getStringExtra(Output.PATH_IMAGE_FACE_NEAR_FULL)
                ?: data.getStringExtra(Output.PATH_IMAGE_FACE_FULL)
            val image = path?.let(::ownedOutput)
            if (image == null || image.length() !in 1..MAX_IMAGE_BYTES) {
                callback?.error("SDK_IMAGE_UNAVAILABLE", "SDK chưa trả về ảnh chân dung hợp lệ.", null)
                return true
            }
            val compare = data.getStringExtra(Output.COMPARE_FACE_RESULT)
            val liveness = data.getStringExtra(Output.LIVENESS_FACE_RESULT)
            if (verifying && (!isObject(compare) || !isObject(liveness))) {
                callback?.error("SDK_RESULT_UNCERTAIN", "Thiếu kết quả Face Matching hoặc Liveness. Không tự gửi lại.", null)
                return true
            }
            callback?.success(mapOf("selfieBytes" to image.readBytes(),
                "source" to "VNPT_ANDROID_3_7_4", "serviceCallsEnabled" to verifying,
                // Evidence only: no client decision about HOP_LE.
                "compareFaceResult" to if (verifying) compare else null,
                "livenessFaceResult" to if (verifying) liveness else null,
                "clientSession" to if (verifying) data.getStringExtra(Output.CLIENT_SESSION_RESULT) else null))
        } catch (_: Exception) {
            callback?.error("SDK_RESULT_UNCERTAIN", "Chưa đọc được kết quả SDK. Không tự gửi lại.", null)
        } finally {
            cleanup(data)
            verifying = false
        }
        return true
    }

    private fun isObject(value: String?): Boolean = try {
        !value.isNullOrBlank() && JSONObject(value).length() > 0
    } catch (_: Exception) { false }

    private fun ownedOutput(path: String): File? = try {
        val file = File(path).canonicalFile
        val roots = listOfNotNull(activity.filesDir, activity.cacheDir,
            activity.externalCacheDir, activity.getExternalFilesDir(null))
        file.takeIf { it.isFile && it.lastModified() >= startedAt - 2_000 && roots.any { root ->
            it.path.startsWith(root.canonicalPath + File.separator)
        } }
    } catch (_: Exception) { null }

    private fun cleanup(data: Intent?) {
        // Only named outputs from this request, within this app; never recurse.
        listOf(Output.PATH_IMAGE_FACE_FULL, Output.PATH_IMAGE_FACE_CROPPED,
            Output.PATH_IMAGE_FACE_NEAR_FULL, Output.PATH_IMAGE_FACE_NEAR_CROPPED,
            Output.PATH_IMAGE_FACE_FAR_FULL, Output.PATH_IMAGE_FACE_FAR_CROPPED,
            Output.PATH_FACE_SCAN3D, Output.PATH_VIDEO_RECORD_FACE).forEach { key ->
            try { data?.getStringExtra(key)?.let { ownedOutput(it)?.delete() } }
            catch (_: Exception) { /* Never delete outside the validated output set. */ }
        }
    }

    private fun fail(code: String, message: String) {
        val callback = pending
        pending = null
        launchIntent = null
        verifying = false
        callback?.error(code, message, null)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        fail("SDK_SESSION_ENDED", "Phiên camera đã kết thúc. Kiểm tra trạng thái trước khi thử lại.")
    }

    companion object {
        private const val ACTIVITY_REQUEST = 37401
        private const val PERMISSION_REQUEST = 37402
        private const val MAX_IMAGE_BYTES = 5L * 1024 * 1024
    }
}
