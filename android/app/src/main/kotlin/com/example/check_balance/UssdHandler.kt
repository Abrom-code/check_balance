package com.example.check_balance

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.telephony.TelephonyManager
import android.telephony.SubscriptionManager
import android.telecom.TelecomManager

class UssdHandler(private var context: Context) {

    /** Allow MainActivity to refresh the context reference after activity recreation. */
    fun updateContext(newContext: Context) {
        context = newContext
    }

    // -------------------------------------------------------------------------
    // Normal-call (visible dialler) path
    // -------------------------------------------------------------------------

    fun dialUssdNormalCall(code: String, subscriptionId: Int?): Boolean {
        // Open the system phone app and immediately place the call.
        // ACTION_CALL requires CALL_PHONE permission and directly initiates
        // the call — no user tap needed, same as tapping a tel: link.
        return try {
            val intent = Intent(Intent.ACTION_CALL).apply {
                data = Uri.fromParts("tel", code, null)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            // Must start from the Activity context on Android 10+
            val startContext = if (context is Activity) context else context.applicationContext
            startContext.startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    // -------------------------------------------------------------------------
    // Silent background USSD path (Android 8+) with normal-call fallback
    // -------------------------------------------------------------------------

    fun sendUssd(
        code: String,
        subscriptionId: Int?,
        useNormalCall: Boolean,
        onResult: (success: Boolean, message: String) -> Unit
    ) {
        // TelephonyManager.sendUssdRequest() only works for apps that are the
        // default dialler or privileged system apps — it will always return
        // USSD_RETURN_FAILURE (-1) for regular apps.  We therefore always use
        // the normal-call path, which opens the system dialler with the full
        // USSD code (including the '#') and lets the carrier process it.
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

    // -------------------------------------------------------------------------
    // Call state helpers
    // -------------------------------------------------------------------------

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

    // -------------------------------------------------------------------------
    // Subscription helpers
    // -------------------------------------------------------------------------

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
