package dev.kuhy.phone_claude

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Carries the method channel to [AskClient] and back. */
class PhoneClaudePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var io: ExecutorService? = null
    private var client: AskClient? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val opened = MethodChannel(binding.binaryMessenger, "dev.kuhy.phone_claude")
        opened.setMethodCallHandler(this)
        channel = opened
        val executor = Executors.newSingleThreadExecutor()
        io = executor
        client = AskClient(
            binding.applicationContext,
            executor,
            { reply -> channel?.invokeMethod("reply", reply) },
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        client?.close()
        client = null
        io?.shutdown()
        io = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "send") {
            result.notImplemented()
            return
        }
        val what = call.argument<Int>("what")
        val id = call.argument<String>("id")
        if (what == null || id == null) {
            result.error("bad_request", "what and id are required", null)
            return
        }
        val files = call.argument<List<Map<String, Any?>>>("files").orEmpty().map {
            Attachment(it["name"] as String, it["bytes"] as ByteArray?, it["path"] as String?)
        }
        val attached = client ?: return result.success(null)
        attached.send(what, id, call.argument<String>("body"), files) { error ->
            if (error == null) result.success(null) else result.error(error, "not handed to claude-phone", null)
        }
    }
}
