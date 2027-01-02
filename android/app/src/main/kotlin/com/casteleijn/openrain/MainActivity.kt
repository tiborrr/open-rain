package com.casteleijn.openrain

import android.os.Bundle
import androidx.core.view.WindowCompat
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Equivalent to enableEdgeToEdge() on androidx.core 1.15 (Flutter's pin).
        // Transparent system bars are set in styles.xml; API 35+ enforces edge-to-edge.
        WindowCompat.setDecorFitsSystemWindows(window, false)
    }

    /** For `AppUpdateController`, in `lib/controllers/app_update_controller.dart`. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.casteleijn.openrain/app_update",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "availableVersionCode" -> readAvailableVersionCode(result)
                else -> result.notImplemented()
            }
        }
    }

    /** The newer version that Google Play has for this device, or null. */
    private fun readAvailableVersionCode(result: MethodChannel.Result) {
        AppUpdateManagerFactory.create(applicationContext).appUpdateInfo
            .addOnSuccessListener { info ->
                val isAvailable =
                    info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE
                result.success(if (isAvailable) info.availableVersionCode() else null)
            }
            // Such as when the app did not come from Google Play.
            .addOnFailureListener { result.error("app_update", it.message, null) }
    }
}
