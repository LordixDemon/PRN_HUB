package app.prnhub.prn_hub

import android.app.PictureInPictureParams
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.util.Rational
import android.view.Display
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    private val pictureInPictureChannel = "app.prnhub/picture_in_picture"
    private val playerChannel = "app.prnhub/player"
    private var pictureInPictureMethodChannel: MethodChannel? = null
    private var playerMethodChannel: MethodChannel? = null
    private var configuredRefreshRate = 0f

    override fun getFlutterShellArgs(): FlutterShellArgs {
        val args = super.getFlutterShellArgs()
        // Older 32-bit TV GPUs spend much longer rasterizing with Vulkan.
        // The BRAVIA profile run is faster with Skia/OpenGL at the same 1080p.
        if (isTelevision() && Build.SUPPORTED_ABIS.none { it == "arm64-v8a" }) {
            args.remove(FlutterShellArgs.ARG_ENABLE_IMPELLER)
            args.add(FlutterShellArgs.ARG_DISABLE_IMPELLER)
        }
        return args
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureAdaptiveRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        configureAdaptiveRefreshRate()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pictureInPictureMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            pictureInPictureChannel,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "enterPictureInPicture") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    !packageManager.hasSystemFeature(
                        PackageManager.FEATURE_PICTURE_IN_PICTURE,
                    )
                ) {
                    result.error(
                        "UNSUPPORTED",
                        "Picture-in-picture is not supported on this device",
                        null,
                    )
                    return@setMethodCallHandler
                }

                val width = (call.argument<Int>("width") ?: 16).coerceAtLeast(1)
                val height = (call.argument<Int>("height") ?: 9).coerceAtLeast(1)
                val aspectRatio =
                    (width.toDouble() / height.toDouble()).coerceIn(1.0 / 2.39, 2.39)
                val params = PictureInPictureParams.Builder()
                    .setAspectRatio(Rational((aspectRatio * 1000).toInt(), 1000))
                    .build()
                try {
                    result.success(enterPictureInPictureMode(params))
                } catch (error: IllegalArgumentException) {
                    result.error("INVALID_ASPECT_RATIO", error.message, null)
                } catch (error: IllegalStateException) {
                    result.error("UNSUPPORTED", error.message, null)
                } catch (error: UnsupportedOperationException) {
                    result.error("UNSUPPORTED", error.message, null)
                }
            }
        }
        playerMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            playerChannel,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTelevision" -> {
                        result.success(isTelevision())
                    }
                    "setKeepScreenOn" -> {
                        window.decorView.keepScreenOn = call.arguments == true
                        result.success(null)
                    }
                    "usesOnScreenNavigationButtons" -> {
                        result.success(usesOnScreenNavigationButtons())
                    }
                    "logNetworkEvent" -> {
                        if (BuildConfig.DEBUG) {
                            val message = (call.arguments as? String).orEmpty().take(3000)
                            Log.i("PRNHubNet", message)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pictureInPictureMethodChannel?.setMethodCallHandler(null)
        pictureInPictureMethodChannel = null
        playerMethodChannel?.setMethodCallHandler(null)
        playerMethodChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pictureInPictureMethodChannel?.invokeMethod(
            "pictureInPictureChanged",
            isInPictureInPictureMode,
        )
    }

    override fun onDestroy() {
        window.decorView.keepScreenOn = false
        pictureInPictureMethodChannel?.setMethodCallHandler(null)
        pictureInPictureMethodChannel = null
        playerMethodChannel?.setMethodCallHandler(null)
        playerMethodChannel = null
        super.onDestroy()
    }

    private fun usesOnScreenNavigationButtons(): Boolean {
        if (isTelevision()) return false
        // Android 8–9 do not support full gesture navigation (only button bar).
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val interactionModeId = resources.getIdentifier(
            "config_navBarInteractionMode",
            "integer",
            "android",
        )
        val interactionMode = if (interactionModeId != 0) {
            resources.getInteger(interactionModeId)
        } else {
            Settings.Secure.getInt(contentResolver, "navigation_mode", -1)
        }
        // 0 = 3-button, 1 = 2-button, 2 = gesture navigation.
        return interactionMode == 0 || interactionMode == 1
    }

    @Suppress("DEPRECATION")
    private fun configureAdaptiveRefreshRate() {
        if (isTelevision()) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        // On Android 11+ (API 30+), let the platform's VRR/LTPO scheduler manage
        // 60/90/120 Hz dynamically instead of locking the window to an idle 60 Hz
        // refresh rate captured during onResume().
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (configuredRefreshRate != 0f) {
                val attributes = window.attributes
                attributes.preferredDisplayModeId = 0
                attributes.preferredRefreshRate = 0f
                window.attributes = attributes
                configuredRefreshRate = 0f
            }
            return
        }

        val currentDisplay: Display = windowManager.defaultDisplay
        val supportedRates = currentDisplay.supportedModes.map { it.refreshRate }
        val selectableRates = listOf(60f, 90f, 120f).mapNotNull { candidate ->
            supportedRates.minByOrNull { supported -> abs(supported - candidate) }
                ?.takeIf { supported -> abs(supported - candidate) < 1f }
        }
        val targetRate = selectableRates.maxOrNull() ?: return
        if (abs(configuredRefreshRate - targetRate) < 1f) return

        val attributes = window.attributes
        attributes.preferredDisplayModeId = 0
        attributes.preferredRefreshRate = targetRate
        window.attributes = attributes
        configuredRefreshRate = targetRate
    }

    private fun isTelevision(): Boolean {
        val mode = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        return mode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }
}
