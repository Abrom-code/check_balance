package com.example.check_balance

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.TelephonyManager
import android.telephony.SubscriptionManager
import android.telecom.TelecomManager

class UssdHandler(private val context: Context) {

    fun sendUssd(
        code: String,
        subscriptionId: Int?,
        onResult: (success: Boolean, message: String) -> Unit
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            onResult(false, "USSD requires Android 8.0+ (API 26)")
            return
        }

        try {
            // Check if call is active first
            if (isCallActive()) {
                onResult(false, "Cannot dial USSD during an active call")
                return
            }

            val baseTm = context.getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
            val tm = if (subscriptionId != null && subscriptionId != -1) {
                baseTm.createForSubscriptionId(subscriptionId)
            } else {
                // Default to default data subscription if available
                val defaultDataSubId = getDefaultDataSubId()
                if (defaultDataSubId != -1) {
                    baseTm.createForSubscriptionId(defaultDataSubId)
                } else {
                    baseTm
                }
            }

            tm.sendUssdRequest(code, object : TelephonyManager.UssdResponseCallback() {
                override fun onReceiveUssdResponse(
                    telephonyManager: TelephonyManager,
                    request: String,
                    response: CharSequence
                ) {
                    onResult(true, response.toString())
                }

                override fun onReceiveUssdResponseFailed(
                    telephonyManager: TelephonyManager,
                    request: String,
                    failureCode: Int
                ) {
                    val failureMessage = when (failureCode) {
                        TelephonyManager.USSD_RETURN_FAILURE -> "USSD Return Failure"
                        else -> "USSD failed with code $failureCode"
                    }
                    onResult(false, failureMessage)
                }
            }, Handler(Looper.getMainLooper()))
        } catch (e: SecurityException) {
            onResult(false, "SecurityException: Phone permission denied. " + e.message)
        } catch (e: Exception) {
            onResult(false, "Exception: " + e.message)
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
