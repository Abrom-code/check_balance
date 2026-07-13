package com.example.check_balance

import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "ussd_channel"
    // Keep a reference so we can update the activity context when the activity resumes
    private lateinit var ussdHandler: UssdHandler

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Pass 'this' (Activity) so ACTION_CALL intents work on Android 10+
        ussdHandler = UssdHandler(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "sendUssd" -> {
                    val code = call.argument<String>("code")
                    val subscriptionId = call.argument<Int>("subscriptionId")
                    val useNormalCall = call.argument<Boolean>("useNormalCall") ?: false
                    if (code != null) {
                        ussdHandler.sendUssd(code, subscriptionId, useNormalCall) { success, message ->
                            val response = mapOf("success" to success, "message" to message)
                            result.success(response)
                        }
                    } else {
                        result.error("INVALID_ARGUMENT", "USSD code is required", null)
                    }
                }
                "getActiveSubscriptions" -> {
                    val subscriptions = ussdHandler.getActiveSubscriptions()
                    result.success(subscriptions)
                }
                "isPhoneCallActive" -> {
                    val isActive = ussdHandler.isCallActive()
                    result.success(isActive)
                }
                "endCall" -> {
                    val ended = ussdHandler.endCall()
                    result.success(ended)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // Refresh context reference in case the activity was recreated
        if (::ussdHandler.isInitialized) {
            ussdHandler.updateContext(this)
        }
    }
}
