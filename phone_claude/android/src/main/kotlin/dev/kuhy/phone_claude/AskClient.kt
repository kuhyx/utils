package dev.kuhy.phone_claude

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.ParcelFileDescriptor
import android.os.RemoteException
import java.io.File
import java.util.concurrent.Executor

/** A file to attach: [bytes], or else the content of [path]. */
class Attachment(val name: String, val bytes: ByteArray?, val path: String?)

private class Outgoing(
    val what: Int,
    val id: String,
    val body: ParcelFileDescriptor?,
    val files: ArrayList<ParcelFileDescriptor>,
    val names: ArrayList<String>,
    /** For a CANCEL: null once the service has it, else why it has not. */
    val done: (String?) -> Unit,
)

/**
 * Talks to claude-phone's AskService. Binds when a request starts and unbinds
 * when none runs. [send] and [close] belong to the main thread, and [emit] is
 * called on it. [io] must run its tasks one at a time, in order.
 */
class AskClient(
    private val context: Context,
    private val io: Executor,
    private val emit: (Map<String, Any?>) -> Unit,
    private val release: (ParcelFileDescriptor) -> Unit = { it.close() },
) {
    private val main = Handler(Looper.getMainLooper())
    private val live = mutableSetOf<String>()
    private val waiting = mutableListOf<Outgoing>()
    private var connection: ServiceConnection? = null
    private var service: Messenger? = null

    private val replies = Messenger(
        Handler(Looper.getMainLooper()) { message ->
            onReply(message)
            true
        },
    )

    /**
     * [done] is called once: at once for everything but a CANCEL, and for a
     * CANCEL when the service has it (null) or cannot get it (a code). A CANCEL
     * is sent also for an id this process never asked: claude-phone may still
     * run it for an earlier one.
     */
    fun send(what: Int, id: String, body: String?, files: List<Attachment>, done: (String?) -> Unit = {}) {
        // Everything goes through io, so a cancel never overtakes its ask.
        if (what != CANCEL) {
            live.add(id)
            done(null)
        } else {
            live.remove(id)
        }
        io.execute {
            val outgoing = try {
                prepare(what, id, body, files, done)
            } catch (error: Exception) {
                main.post { fail(id, "bad_request", "cannot read a file: ${error.message}") }
                return@execute
            }
            main.post { deliver(outgoing) }
        }
    }

    /** Cancels what still runs and unbinds. */
    fun close() {
        for (id in live.toList()) {
            service?.let { transmit(it, Outgoing(CANCEL, id, null, arrayListOf(), arrayListOf()) {}) }
        }
        live.clear()
        takeCancels().forEach { it.done("disconnected") }
        unbindIfIdle()
    }

    private fun prepare(
        what: Int,
        id: String,
        body: String?,
        files: List<Attachment>,
        done: (String?) -> Unit,
    ): Outgoing {
        val opened = arrayListOf<ParcelFileDescriptor>()
        try {
            val names = ArrayList(files.map { it.name })
            for (file in files) {
                opened.add(
                    if (file.bytes != null) {
                        unnamed(file.bytes)
                    } else {
                        ParcelFileDescriptor.open(File(file.path!!), ParcelFileDescriptor.MODE_READ_ONLY)
                    },
                )
            }
            val bodyFd = body?.let { unnamed(it.toByteArray()) }
            return Outgoing(what, id, bodyFd, opened, names, done)
        } catch (error: Exception) {
            opened.forEach { it.close() }
            throw error
        }
    }

    /** A descriptor of a file that already has no name. */
    private fun unnamed(bytes: ByteArray): ParcelFileDescriptor {
        val file = File.createTempFile("phone_claude", null, context.cacheDir)
        try {
            file.writeBytes(bytes)
            return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        } finally {
            file.delete()
        }
    }

    private fun deliver(outgoing: Outgoing) {
        if (outgoing.what == CANCEL) {
            val unsent = waiting.filter { it.id == outgoing.id && it.what != CANCEL }
            unsent.forEach(::discard)
            waiting.removeAll(unsent)
            val bound = service
            if (bound != null) {
                outgoing.done(if (transmit(bound, outgoing)) null else "disconnected")
                unbindIfIdle()
                return
            }
            waiting.add(outgoing)
            if (connection == null) bind()
            return
        }
        if (outgoing.id !in live) {
            discard(outgoing)
            return
        }
        val bound = service
        if (bound != null) {
            transmit(bound, outgoing)
            return
        }
        waiting.add(outgoing)
        if (connection == null) bind()
    }

    /** False when the service did not get it; every request has ended then. */
    private fun transmit(to: Messenger, outgoing: Outgoing): Boolean {
        val message = Message.obtain(null, outgoing.what)
        message.replyTo = replies
        message.data = Bundle().apply {
            putString("id", outgoing.id)
            outgoing.body?.let { putParcelable("body", it) }
            if (outgoing.files.isNotEmpty()) {
                putParcelableArrayList("files", outgoing.files)
                putStringArrayList("names", outgoing.names)
            }
        }
        try {
            to.send(message)
            return true
        } catch (error: RemoteException) {
            lost("disconnected", "${error.message}")
            return false
        } finally {
            // The transaction holds its own copies.
            discard(outgoing)
        }
    }

    private fun discard(outgoing: Outgoing) {
        outgoing.body?.let(release)
        outgoing.files.forEach(release)
    }

    private fun bind() {
        val bound = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                if (connection !== this) return
                val messenger = Messenger(binder)
                service = messenger
                // One by one: a cancel still waiting keeps the binding.
                while (service != null && waiting.isNotEmpty()) deliver(waiting.removeAt(0))
            }

            override fun onServiceDisconnected(name: ComponentName) = gone()

            override fun onBindingDied(name: ComponentName) = gone()

            override fun onNullBinding(name: ComponentName) = gone()

            private fun gone() {
                if (connection === this) lost("disconnected", "claude-phone's service stopped")
            }
        }
        connection = bound
        val intent = Intent().setComponent(ComponentName(PACKAGE, "$PACKAGE.AskService"))
        try {
            if (!context.bindService(intent, bound, Context.BIND_AUTO_CREATE)) {
                lost("not_installed", "")
            }
        } catch (error: SecurityException) {
            lost("not_allowed", "${error.message}")
        }
    }

    /** Ends every request with [code]. */
    private fun lost(code: String, detail: String) {
        val ids = live.toList()
        val cancels = takeCancels()
        ids.forEach { fail(it, code, detail) }
        // Without claude-phone nothing runs, so there is nothing to withdraw.
        cancels.forEach { it.done(code.takeIf { c -> c != "not_installed" }) }
        unbindIfIdle()
    }

    private fun takeCancels(): List<Outgoing> {
        val cancels = waiting.filter { it.what == CANCEL }
        waiting.removeAll(cancels)
        return cancels
    }

    private fun fail(id: String, code: String, detail: String) {
        if (!live.remove(id)) return
        unbindIfIdle()
        emit(mapOf("what" to FAILED, "id" to id, "code" to code, "detail" to detail, "resetsAt" to 0L))
    }

    private fun unbindIfIdle() {
        if (live.isNotEmpty() || waiting.any { it.what == CANCEL }) return
        waiting.forEach(::discard)
        waiting.clear()
        service = null
        connection?.let {
            connection = null
            try {
                context.unbindService(it)
            } catch (_: IllegalArgumentException) {
                // The system dropped the binding already.
            }
        }
    }

    @Suppress("DEPRECATION") // getParcelable(key, class) needs API 33.
    private fun onReply(message: Message) {
        // The message is reused after this call, so take everything now.
        val what = message.what
        val data = message.data
        data.classLoader = ParcelFileDescriptor::class.java.classLoader
        val id = data.getString("id") ?: return
        val body = data.getParcelable<ParcelFileDescriptor>("body")
        val code = data.getString("code")
        val detail = data.getString("detail")
        val resetsAt = data.getLong("resets_at")
        // A late reply, maybe after close() and after io was shut down.
        if (id !in live) {
            body?.let(release)
            return
        }
        // Reading off the main thread, through io, keeps the replies in order.
        io.execute {
            val text = try {
                body?.let { ParcelFileDescriptor.AutoCloseInputStream(it).use { s -> s.readBytes() } }
                    ?.toString(Charsets.UTF_8)
            } catch (_: Exception) {
                null
            }
            main.post {
                if (id !in live) return@post
                if (what != STATE) {
                    live.remove(id)
                    unbindIfIdle()
                }
                emit(
                    mapOf(
                        "what" to what,
                        "id" to id,
                        "body" to text,
                        "code" to code,
                        "detail" to detail,
                        "resetsAt" to resetsAt,
                    ),
                )
            }
        }
    }

    companion object {
        const val PACKAGE = "com.kuhy.claude_phone"
        const val CANCEL = 2
        const val STATE = 10
        const val FAILED = 12
    }
}
