package com.example.ussd_channel.ussd_channel

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.telephony.TelephonyManager
import android.telephony.SubscriptionManager
import android.telecom.TelecomManager
import androidx.annotation.NonNull
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/** UssdChannelPlugin */
class UssdChannelPlugin :
    FlutterPlugin,
    MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private lateinit var ussdHandler: UssdHandler

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        ussdHandler = UssdHandler(context)
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "ussd_channel")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(
        call: MethodCall,
        result: Result
    ) {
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

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }
}

class UssdHandler(private val context: Context) {

    fun dialUssdNormalCall(code: String, subscriptionId: Int?): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_CALL).apply {
                data = Uri.fromParts("tel", code, null)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    fun sendUssd(
        code: String,
        subscriptionId: Int?,
        useNormalCall: Boolean,
        onResult: (success: Boolean, message: String) -> Unit
    ) {
        if (isCallActive()) {
            onResult(false, "Cannot dial USSD during an active call")
            return
        }

        val success = dialUssdNormalCall(code, subscriptionId)
        if (success) {
            onResult(true, "Normal SIM call initiated.")
        } else {
            onResult(false, "Failed to initiate normal SIM call.")
        }
    }

    fun isCallActive(): Boolean {
        return try {
            val telecomManager = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
            if (telecomManager != null && telecomManager.isInCall) {
                true
            } else {
                val telephonyManager = context.getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
                @Suppress("DEPRECATION")
                telephonyManager.callState != TelephonyManager.CALL_STATE_IDLE
            }
        } catch (e: Exception) {
            false
        }
    }

    fun endCall(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val telecomManager = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                if (telecomManager != null) {
                    @Suppress("DEPRECATION", "MissingPermission")
                    telecomManager.endCall()
                    true
                } else {
                    false
                }
            } else {
                false
            }
        } catch (e: Exception) {
            false
        }
    }

    fun getDefaultDataSubId(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            SubscriptionManager.getDefaultDataSubscriptionId()
        } else {
            -1
        }
    }

    fun getActiveSubscriptions(): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()
        try {
            val subscriptionManager = context.getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE) as? SubscriptionManager
            if (subscriptionManager != null) {
                val activeList = subscriptionManager.activeSubscriptionInfoList
                val defaultDataId = getDefaultDataSubId()
                if (activeList != null) {
                    for (info in activeList) {
                        val subMap = mutableMapOf<String, Any>()
                        subMap["subscriptionId"] = info.subscriptionId
                        subMap["simSlotIndex"] = info.simSlotIndex
                        subMap["displayName"] = info.displayName.toString()
                        subMap["carrierName"] = info.carrierName.toString()
                        subMap["isDefaultData"] = (info.subscriptionId == defaultDataId)
                        result.add(subMap)
                    }
                }
            }
        } catch (e: SecurityException) {
            // Permission not granted
        } catch (e: Exception) {
            // General exception
        }
        return result
    }
}
