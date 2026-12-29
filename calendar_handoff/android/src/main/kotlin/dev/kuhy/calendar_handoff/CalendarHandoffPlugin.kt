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
import io.flutter.plugin.common.PluginRegistry
import kotlin.concurrent.thread

/**
 * Hands events to kuhy's own calendar app (repo google-calendar-client) and to no other one.
 * The Dart side is `lib/calendar_handoff.dart`. Both ways answer whether that app took them.
 *
 * The way back: kuhy's Tasks app (repo universal-todo-lock) starts this app with [OPEN_TODO] and the id of what it
 * keeps there, and the Dart side shows it. Tasks asks [GivenTasksProvider] for what there is to do.
 */
class CalendarHandoffPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var context: Context? = null
    private var channel: MethodChannel? = null
    private var activity: ActivityPluginBinding? = null

    /** The to-do to show, until the Dart side asks for it. */
    private var todo: String? = null
    private var listening = false

    private val newIntents = PluginRegistry.NewIntentListener { intent ->
        val id = todoOf(intent)
        if (listening && id != null) channel?.invokeMethod(TODO, id) else todo = id ?: todo
        false // The app's own listeners see it too.
    }

    private val saved = object : ActivityPluginBinding.OnSaveInstanceStateListener {
        override fun onSaveInstanceState(bundle: Bundle) = Unit

        /** Android cleared the app from memory and builds it again: the intent it has was shown before. */
        override fun onRestoreInstanceState(bundle: Bundle?) {
            if (bundle != null) todo = null
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == TODO) {
            listening = true
            result.success(todo)
            todo = null
            return
        }
        val here = context
        if (call.method == "give") {
            if (here != null) GivenTasksProvider.give(here, call.arguments<Map<String, String>>().orEmpty())
            return result.success(null)
        }
        val events = call.argument<String>(EVENTS)
        if (events == null || here == null) return result.success(false)
        when (call.method) {
            "add" -> result.success(add(here, events))
            "keep" -> {
                GivenTasksProvider.give(here, mapOf(EVENTS to events))
                keep(here, events, result)
            }
            else -> result.notImplemented()
        }
    }

    /** Opens the calendar app with the events filled in. */
    private fun add(here: Context, events: String): Boolean {
        val intent = Intent("$CALENDAR.ADD_EVENTS").setPackage(CALENDAR).putExtra(EVENTS, events)
        val from = activity?.activity ?: here.also { intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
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
        listening = false
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        attach(binding)
        val intent = binding.activity.intent
        // From the recent apps comes the intent of the first start again.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) todo = todoOf(intent)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = attach(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onDetachedFromActivity() {
        activity?.removeOnNewIntentListener(newIntents)
        activity?.removeOnSaveStateListener(saved)
        activity = null
    }

    private fun attach(binding: ActivityPluginBinding) {
        activity = binding
        binding.addOnNewIntentListener(newIntents)
        binding.addOnSaveStateListener(saved)
    }

    private fun todoOf(intent: Intent) = if (intent.action == OPEN_TODO) intent.getStringExtra("id") else null

    private companion object {
        const val CALENDAR = "com.kuhy.google_calendar_client"
        const val EVENTS = "events"
        const val TODO = "todo"

        /** Tasks sends it, and an app that listens has it in an intent filter of its activity. */
        const val OPEN_TODO = "com.kuhy.OPEN_TODO"
    }
}
