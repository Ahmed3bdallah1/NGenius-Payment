package com.magicclean.ngenius_payment

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry
import payment.sdk.android.PaymentClient
import payment.sdk.android.cardpayment.CardPaymentData
import payment.sdk.android.cardpayment.CardPaymentRequest

/** NgeniusPaymentPlugin */
class NgeniusPaymentPlugin :
    FlutterPlugin,
    MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {
    private lateinit var channel: MethodChannel
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingResult: Result? = null

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "ngenius_payment")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(
        call: MethodCall,
        result: Result,
    ) {
        when (call.method) {
            "getPlatformVersion" -> {
                result.success("Android ${android.os.Build.VERSION.RELEASE}")
            }
            "launchCardPayment" -> launchCardPayment(call, result)
            "isApplePayAvailable" -> result.success(false)
            else -> result.notImplemented()
        }
    }

    private fun launchCardPayment(
        call: MethodCall,
        result: Result,
    ) {
        val activity = this.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Activity is not attached", null)
            return
        }
        if (pendingResult != null) {
            result.error("IN_PROGRESS", "A payment is already in progress", null)
            return
        }

        val authUrl = call.argument<String>("authUrl")
        val payPageUrl = call.argument<String>("payPageUrl")
        val outletReference = call.argument<String>("outletReference") ?: ""

        if (authUrl.isNullOrBlank() || payPageUrl.isNullOrBlank()) {
            result.error("INVALID_ARGS", "authUrl and payPageUrl are required", null)
            return
        }

        val code =
            payPageUrl
                .substringAfter("code=", "")
                .substringBefore("&")
                .takeIf { it.isNotBlank() }
                ?: payPageUrl

        pendingResult = result

        try {
            val client = PaymentClient(activity, outletReference.ifBlank { "magic-clean" })
            client.launchCardPayment(
                request =
                    CardPaymentRequest
                        .builder()
                        .gatewayUrl(authUrl)
                        .code(code)
                        .build(),
                requestCode = CARD_PAYMENT_REQUEST_CODE,
            )
        } catch (e: Exception) {
            pendingResult = null
            result.error("LAUNCH_FAILED", e.message, null)
        }
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ): Boolean {
        if (requestCode != CARD_PAYMENT_REQUEST_CODE) return false

        val result = pendingResult ?: return true
        pendingResult = null

        if (data == null) {
            result.success(
                mapOf(
                    "status" to "cancelled",
                    "message" to "No payment data returned",
                ),
            )
            return true
        }

        try {
            val paymentData = CardPaymentData.getFromIntent(data)
            val status =
                when (paymentData.code) {
                    CardPaymentData.STATUS_PAYMENT_AUTHORIZED -> "authorised"
                    CardPaymentData.STATUS_PAYMENT_CAPTURED,
                    CardPaymentData.STATUS_PAYMENT_PURCHASED,
                    -> "success"
                    CardPaymentData.STATUS_PAYMENT_FAILED -> "failed"
                    CardPaymentData.STATUS_POST_AUTH_REVIEW -> "post_auth_review"
                    CardPaymentData.STATUS_PARTIALLY_AUTHORISED -> "partially_authorised"
                    CardPaymentData.STATUS_GENERIC_ERROR -> "failed"
                    else -> "unknown"
                }
            result.success(
                mapOf(
                    "status" to status,
                    "message" to (paymentData.reason ?: ""),
                ),
            )
        } catch (e: Exception) {
            result.success(
                mapOf(
                    "status" to "cancelled",
                    "message" to (e.message ?: "Payment cancelled"),
                ),
            )
        }
        return true
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }

    companion object {
        private const val CARD_PAYMENT_REQUEST_CODE = 99123
    }
}
