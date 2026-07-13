package com.example.check_balance

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.TelephonyManager
import android.telephony.SubscriptionManager
import android.telecom.TelecomManager
import android.telecom.PhoneAccountHandle

class UssdHandler(private val context: Context) {

    fun dialUssdNormalCall(code: String, subscriptionId: Int?): Boolean {
        try {
            val encodedCode = Uri.encode(code)
            val intent = Intent(Intent.ACTION_CALL).apply {
                data = Uri.parse("tel:$encodedCode")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }

            if (subscriptionId != null && subscriptionId != -1) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val telecomManager = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                    val subscriptionManager = context.getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE) as? SubscriptionManager
                    if (telecomManager != null && subscriptionManager != null) {
                        try {
                            val activeList = subscriptionManager.activeSubscriptionInfoList
                            if (activeList != null) {
                                for (info in activeList) {
                                    if (info.subscriptionId == subscriptionId) {
                                        val iccId = info.iccId ?: ""
                                        val list = telecomManager.callCapablePhoneAccounts
                                        for (handle in list) {
                                            if (handle.id == subscriptionId.toString() || 
                                                (iccId.isNotEmpty() && handle.id.contains(iccId))) {
                                                intent.putExtra(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle)
                                                break
                                            }
                                        }
                                        val slotIndex = info.simSlotIndex
                                        intent.putExtra("com.android.phone.force.slot", true)
                                        intent.putExtra("Cdma_Subscription", subscriptionId)
                                        intent.putExtra("subscription", subscriptionId.toLong())
                                        intent.putExtra("phone", subscriptionId)
                                        intent.putExtra("slot", slotIndex)
                                        intent.putExtra("simSlot", slotIndex)
                                        intent.putExtra("simId", subscriptionId)
                                        break
                                    }
                                }
                            }
                        } catch (e: SecurityException) {
                            // ignore
                        }
                    }
                } else {
                    intent.putExtra("com.android.phone.force.slot", true)
                    intent.putExtra("subscription", subscriptionId.toLong())
                    intent.putExtra("phone", subscriptionId)
                }
            }

            context.startActivity(intent)
            return true
        } catch (e: Exception) {
            return false
        }
    }

    fun sendUssd(
        code: String,
        subscriptionId: Int?,
        useNormalCall: Boolean,
        onResult: (success: Boolean, message: String) -> Unit
    ) {
        if (useNormalCall || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            val success = dialUssdNormalCall(code, subscriptionId)
            if (success) {
                onResult(true, "Normal SIM call initiated.")
            } else {
                onResult(false, "Failed to initiate normal SIM call.")
            }
            return
        }

        try {
            if (isCallActive()) {
                onResult(false, "Cannot dial USSD during an active call")
                return
            }

            val baseTm = context.getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
            val tm = if (subscriptionId != null && subscriptionId != -1) {
                baseTm.createForSubscriptionId(subscriptionId)
            } else {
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
                    // Try to fall back to normal call
                    val success = dialUssdNormalCall(code, subscriptionId)
                    if (success) {
                        onResult(true, "Background USSD failed ($failureCode). Fell back to normal call.")
                    } else {
                        val failureMessage = when (failureCode) {
                            TelephonyManager.USSD_RETURN_FAILURE -> "USSD Return Failure"
                            else -> "USSD failed with code $failureCode"
                        }
                        onResult(false, failureMessage)
                    }
                }
            }, Handler(Looper.getMainLooper()))
        } catch (e: SecurityException) {
            // Try to fall back to normal call on SecurityException
            val success = dialUssdNormalCall(code, subscriptionId)
            if (success) {
                onResult(true, "SecurityException: ${e.message}. Fell back to normal call.")
            } else {
                onResult(false, "SecurityException: Phone permission denied. " + e.message)
            }
        } catch (e: Exception) {
            // Try to fall back to normal call on other Exception
            val success = dialUssdNormalCall(code, subscriptionId)
            if (success) {
                onResult(true, "Exception: ${e.message}. Fell back to normal call.")
            } else {
                onResult(false, "Exception: " + e.message)
            }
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
