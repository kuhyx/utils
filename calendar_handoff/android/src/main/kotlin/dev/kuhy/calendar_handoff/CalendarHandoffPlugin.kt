package dev.kuhy.calendar_handoff

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/**
 * Hands events to kuhy's own calendar app (repo google-calendar-client) and to no other one.
 * The Dart side is `lib/calendar_handoff.dart`. Both ways answer whether that app took them.
 */
class CalendarHandoffPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var context: Context? = null
    private var channel: MethodChannel? = null
    private var activity: Activity? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val events = call.argument<String>(EVENTS)
        val here = context
        if (events == null || here == null) return result.success(false)
        when (call.method) {
            "add" -> result.success(add(here, events))
            "keep" -> keep(here, events, result)
            else -> result.notImplemented()
        }
    }

    /** Opens the calendar app with the events filled in. */
    private fun add(here: Context, events: String): Boolean {
        val intent = Intent("$CALENDAR.ADD_EVENTS").setPackage(CALENDAR).putExtra(EVENTS, events)
        val from = activity ?: here.also { intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        return try {
            from.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    /** Gives the events to the calendar app's provider; that may have to start the app first. */
    private fun keep(here: Context, events: String, result: MethodChannel.Result) {
        thread(name = "calendar_handoff") {
            val taken = try {
                here.contentResolver
                    .call(Uri.parse("content://$CALENDAR.keep"), "keep", null, Bundle().apply { putString(EVENTS, events) })
                    ?.getBoolean("kept") ?: false
            } catch (_: IllegalArgumentException) {
                false // No calendar app, or one from before 0.1.8.
            } catch (_: SecurityException) {
                false // This app is signed with another key.
            }
            Handler(Looper.getMainLooper()).post { result.success(taken) }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.kuhy/calendar_handoff")
            .also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity = null
    }

    private companion object {
        const val CALENDAR = "com.kuhy.google_calendar_client"
        const val EVENTS = "events"
    }
}
