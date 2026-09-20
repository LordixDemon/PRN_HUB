package app.prnhub.prn_hub

import android.app.PictureInPictureParams
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.util.Rational
import android.view.Display
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    private val pictureInPictureChannel = "app.prnhub/picture_in_picture"
    private val playerChannel = "app.prnhub/player"
    private var pictureInPictureMethodChannel: MethodChannel? = null
    private var playerMethodChannel: MethodChannel? = null
    private var configuredRefreshRate = 0f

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
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                    result.error(
                        "UNSUPPORTED",
                        "Picture-in-picture requires Android 8.0 or newer",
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
                }
            }
        }
        playerMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            playerChannel,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepScreenOn" -> {
                        window.decorView.keepScreenOn = call.arguments == true
                        result.success(null)
                    }
                    "usesOnScreenNavigationButtons" -> {
                        result.success(usesOnScreenNavigationButtons())
                    }
                    "logNetworkEvent" -> {
                        val message = (call.arguments as? String).orEmpty().take(3000)
                        Log.i("PRNHubNet", message)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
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
        super.onDestroy()
    }

    private fun usesOnScreenNavigationButtons(): Boolean {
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
        return interactionMode == 0
    }

    @Suppress("DEPRECATION")
    private fun configureAdaptiveRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return

        val currentDisplay: Display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display ?: return
        } else {
            windowManager.defaultDisplay
        }
        val supportedRates = currentDisplay.supportedModes.map { it.refreshRate }
        val currentRate = currentDisplay.mode.refreshRate
        val selectableRates = listOf(60f, 90f, 120f).mapNotNull { candidate ->
            supportedRates.minByOrNull { supported -> abs(supported - candidate) }
                ?.takeIf { supported -> abs(supported - candidate) < 1f }
        }
        val targetRate = selectableRates
            .minByOrNull { supported -> abs(supported - currentRate) }
            ?: return
        if (abs(configuredRefreshRate - targetRate) < 1f) return

        val attributes = window.attributes
        attributes.preferredDisplayModeId = 0
        attributes.preferredRefreshRate = targetRate
        window.attributes = attributes
        configuredRefreshRate = targetRate
    }
}
