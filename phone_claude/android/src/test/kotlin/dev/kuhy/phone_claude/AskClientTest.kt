package dev.kuhy.phone_claude

import android.app.Application
import android.content.ComponentName
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.ParcelFileDescriptor
import java.io.File
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private class Got(val what: Int, val id: String, val body: String?, val files: Map<String, String>)

/** The service's side of the contract, in this process. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class AskClientTest {
    private val app: Application = RuntimeEnvironment.getApplication()
    private val component = ComponentName(AskClient.PACKAGE, "${AskClient.PACKAGE}.AskService")
    private val got = mutableListOf<Got>()
    private val replies = mutableListOf<Map<String, Any?>>()
    private var replyTo: Messenger? = null
    private lateinit var client: AskClient

    private val service = Messenger(
        Handler(Looper.getMainLooper()) { message ->
            receive(message)
            true
        },
    )

    @Before
    fun setUp() {
        shadowOf(app).setComponentNameAndServiceForBindService(component, service.binder)
        // In one process nothing duplicates the descriptors, so keep them open.
        client = AskClient(app, Executor { it.run() }, { replies.add(it) }, {})
    }

    @Suppress("DEPRECATION")
    private fun receive(message: Message) {
        val data = message.data
        replyTo = message.replyTo
        val names = data.getStringArrayList("names").orEmpty()
        val files = data.getParcelableArrayList<ParcelFileDescriptor>("files").orEmpty()
        got.add(
            Got(
                message.what,
                data.getString("id")!!,
                data.getParcelable<ParcelFileDescriptor>("body")?.let(::read),
                names.zip(files.map(::read)).toMap(),
            ),
        )
    }

    private fun read(fd: ParcelFileDescriptor): String =
        ParcelFileDescriptor.AutoCloseInputStream(fd).use { it.readBytes().toString(Charsets.UTF_8) }

    private fun idle() = shadowOf(Looper.getMainLooper()).idle()

    private fun reply(what: Int, id: String, fill: Bundle.() -> Unit) {
        val message = Message.obtain(null, what)
        message.data = Bundle().apply {
            putString("id", id)
            fill()
        }
        replyTo!!.send(message)
        idle()
    }

    private fun body(text: String): ParcelFileDescriptor {
        val file = File.createTempFile("reply", null, app.cacheDir)
        file.writeText(text)
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    private fun unbound() = shadowOf(app).unboundServiceConnections.size

    @Test
    fun askSendsBodyAndFilesAndBringsRepliesBack() {
        val path = File(app.cacheDir, "b.txt").apply { writeText("from disk") }.path
        client.send(
            1,
            "A",
            "{\"v\":1}",
            listOf(Attachment("a.txt", "in memory".toByteArray(), null), Attachment("b.txt", null, path)),
        )
        idle()

        assertEquals(1, got.single().what)
        assertEquals("{\"v\":1}", got.single().body)
        assertEquals(mapOf("a.txt" to "in memory", "b.txt" to "from disk"), got.single().files)

        reply(AskClient.STATE, "A") { putParcelable("body", body("{\"state\":\"queued\"}")) }
        assertEquals(0, unbound())
        reply(11, "A") { putParcelable("body", body("{\"text\":\"zażółć\"}")) }

        assertEquals(listOf(10, 11), replies.map { it["what"] })
        assertEquals("{\"text\":\"zażółć\"}", replies.last()["body"])
        assertEquals(1, unbound())
    }

    @Test
    fun failureCarriesItsFields() {
        client.send(1, "A", "{}", emptyList())
        idle()
        reply(AskClient.FAILED, "A") {
            putString("code", "limit")
            putString("detail", "until noon")
            putLong("resets_at", 1234L)
        }

        assertEquals("limit", replies.single()["code"])
        assertEquals("until noon", replies.single()["detail"])
        assertEquals(1234L, replies.single()["resetsAt"])
    }

    @Test
    fun staysBoundWhileAnotherRuns() {
        client.send(1, "A", "{}", emptyList())
        client.send(3, "S", null, emptyList())
        idle()
        reply(13, "S") { putParcelable("body", body("{}")) }

        assertEquals(listOf("A", "S"), got.map { it.id })
        assertEquals(0, unbound())
    }

    @Test
    fun cancelReachesTheServiceAndUnbinds() {
        client.send(1, "A", "{}", emptyList())
        idle()
        client.send(AskClient.CANCEL, "A", null, emptyList())
        idle()

        assertEquals(listOf(1, 2), got.map { it.what })
        assertEquals(1, unbound())
        assertTrue(replies.isEmpty())
    }

    @Test
    fun cancelBeforeTheBindDropsTheAskButSendsTheCancel() {
        client.send(1, "A", "{}", emptyList())
        client.send(AskClient.CANCEL, "A", null, emptyList())
        idle()

        assertEquals(listOf(2), got.map { it.what })
        assertTrue(replies.isEmpty())
        assertEquals(1, unbound())
    }

    @Test
    fun cancelOfAnUnknownIdBindsAndIsConfirmedOnceSent() {
        val told = mutableListOf<String?>()
        client.send(AskClient.CANCEL, "OLD", null, emptyList()) { told.add(it) }
        assertTrue(told.isEmpty())
        idle()

        assertEquals(listOf("2 OLD"), got.map { "${it.what} ${it.id}" })
        assertEquals(listOf<String?>(null), told)
        assertEquals(1, unbound())
    }

    @Test
    fun everyWaitingCancelIsSent() {
        val told = mutableListOf<String?>()
        client.send(AskClient.CANCEL, "A", null, emptyList()) { told.add(it) }
        client.send(AskClient.CANCEL, "B", null, emptyList()) { told.add(it) }
        idle()

        assertEquals(listOf("A", "B"), got.map { it.id })
        assertEquals(listOf<String?>(null, null), told)
        assertEquals(1, unbound())
    }

    @Test
    fun aCancelTheServiceNeverGetsIsNotConfirmed() {
        val told = mutableListOf<String?>()
        shadowOf(app).setUnbindServiceCallsOnServiceDisconnected(false)
        client.send(AskClient.CANCEL, "A", null, emptyList()) { told.add(it) }
        // The io task has posted the delivery; the connection is not there yet.
        shadowOf(Looper.getMainLooper()).runOneTask()
        shadowOf(app).boundServiceConnections.single().onServiceDisconnected(component)
        idle()

        assertEquals(listOf<String?>("disconnected"), told)
        assertTrue(got.isEmpty())
    }

    @Test
    fun withoutClaudePhoneACancelIsConfirmed() {
        val told = mutableListOf<String?>()
        shadowOf(app).declareComponentUnbindable(component)
        client.send(AskClient.CANCEL, "A", null, emptyList()) { told.add(it) }
        idle()

        assertEquals(listOf<String?>(null), told)
    }

    @Test
    fun aDyingServiceEndsEveryRequest() {
        client.send(1, "A", "{}", emptyList())
        client.send(1, "B", "{}", emptyList())
        idle()
        shadowOf(app).boundServiceConnections.single().onServiceDisconnected(component)
        idle()

        assertEquals(listOf("disconnected", "disconnected"), replies.map { it["code"] })
        assertEquals(1, unbound())
    }

    @Test
    fun withoutClaudePhoneIsNotInstalled() {
        shadowOf(app).declareComponentUnbindable(component)
        client.send(3, "S", null, emptyList())
        idle()

        assertEquals("not_installed", replies.single()["code"])
    }

    @Test
    fun anUnreadableFileIsABadRequest() {
        client.send(1, "A", "{}", listOf(Attachment("x", null, "/no/such/file")))
        idle()

        assertEquals("bad_request", replies.single()["code"])
        assertNull(got.firstOrNull())
    }

    @Test
    fun closeCancelsWhatRuns() {
        client.send(1, "A", "{}", emptyList())
        idle()
        client.close()
        idle()

        assertEquals(listOf(1, 2), got.map { it.what })
        assertEquals(1, unbound())
    }

    @Test
    fun aReplyAfterCloseNeverReachesTheShutDownExecutor() {
        val io = Executors.newSingleThreadExecutor()
        io.shutdown()
        var shutDown = false
        client = AskClient(
            app,
            Executor { if (shutDown) io.execute(it) else it.run() },
            { replies.add(it) },
            {},
        )
        client.send(1, "A", "{}", emptyList())
        idle()
        client.close()
        shutDown = true
        reply(AskClient.FAILED, "A") { putString("code", "cancelled") }

        assertTrue(replies.isEmpty())
    }
}
