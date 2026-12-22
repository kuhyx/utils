package dev.kuhy.platform_location

import android.content.Context
import android.location.Location
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.location.LocationListenerCompat
import androidx.core.location.LocationManagerCompat
import androidx.core.location.LocationRequestCompat
import io.flutter.plugin.common.EventChannel

/**
 * The `dev.kuhy/platform_location/fixes` stream: LocationManager updates on
 * the main looper, removed on cancel. Errors reach the Dart stream as a
 * PlatformException ("unavailable", "denied", "provider_disabled").
 *
 * The best provider (GPS with fine location) feeds the stream. After a tunnel
 * GPS can stay silent for minutes, so a silence is handled twice: the next
 * providers (fused, network) are heard once the best one has been quiet for
 * [FALLBACK_AFTER_MS], and the best one is registered afresh every
 * [RESTART_AFTER_MS] until it speaks again.
 */
internal class FixStream(private val ctx: Context) : EventChannel.StreamHandler {

    private val handler = Handler(Looper.getMainLooper())
    private val listeners = mutableMapOf<String, LocationListenerCompat>()
    private var lastPrimaryMs = 0L
    private var restart: Runnable? = null

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        stop()
        val intervalMs = ((arguments as? Map<*, *>)?.get("intervalMs") as? Number)
            ?.toLong() ?: DEFAULT_INTERVAL_MS
        val providers = Locations.candidates(ctx, Locations.locationManager(ctx))
        val primary = providers.firstOrNull()
            ?: return sink.error("unavailable", "no permission or provider", null)
        lastPrimaryMs = SystemClock.elapsedRealtime()
        if (!register(primary, intervalMs, sink, primary = true) { onPrimary(it, sink) }) return
        for (fallback in providers.drop(1)) {
            register(fallback, intervalMs, sink) {
                if (silentMs() >= FALLBACK_AFTER_MS) sink.success(Locations.toMap(it))
            }
        }
        val again = object : Runnable {
            override fun run() {
                if (silentMs() >= RESTART_AFTER_MS) {
                    Log.w(TAG, "$primary silent for ${silentMs() / 1000} s; asking again")
                    unregister(primary)
                    register(primary, intervalMs, sink, primary = true) { onPrimary(it, sink) }
                }
                handler.postDelayed(this, RESTART_AFTER_MS)
            }
        }
        restart = again
        handler.postDelayed(again, RESTART_AFTER_MS)
    }

    override fun onCancel(arguments: Any?) = stop()

    private fun silentMs(): Long = SystemClock.elapsedRealtime() - lastPrimaryMs

    private fun onPrimary(location: Location, sink: EventChannel.EventSink) {
        lastPrimaryMs = SystemClock.elapsedRealtime()
        sink.success(Locations.toMap(location))
    }

    /** Listens to [provider]; false (and an error on [sink]) without permission. */
    private fun register(
        provider: String,
        intervalMs: Long,
        sink: EventChannel.EventSink,
        primary: Boolean = false,
        onFix: (Location) -> Unit,
    ): Boolean {
        val request = LocationRequestCompat.Builder(intervalMs)
            .setQuality(LocationRequestCompat.QUALITY_HIGH_ACCURACY)
            .setMinUpdateIntervalMillis(intervalMs / 2)
            .build()
        val l = object : LocationListenerCompat {
            override fun onLocationChanged(location: Location) = onFix(location)

            override fun onProviderDisabled(disabled: String) {
                // A fallback going away costs nothing; the main one is an error.
                if (primary && disabled == provider) {
                    sink.error("provider_disabled", "$provider was switched off", null)
                }
            }
        }
        return try {
            LocationManagerCompat.requestLocationUpdates(
                Locations.locationManager(ctx),
                provider,
                request,
                ContextCompat.getMainExecutor(ctx),
                l,
            )
            listeners[provider] = l
            true
        } catch (e: SecurityException) {
            sink.error("denied", e.message, null)
            false
        }
    }

    private fun unregister(provider: String) {
        val l = listeners.remove(provider) ?: return
        LocationManagerCompat.removeUpdates(Locations.locationManager(ctx), l)
    }

    private fun stop() {
        restart?.let(handler::removeCallbacks)
        restart = null
        listeners.keys.toList().forEach(::unregister)
    }

    private companion object {
        const val TAG = "platform_location"
        const val DEFAULT_INTERVAL_MS = 2000L
        const val FALLBACK_AFTER_MS = 8_000L
        const val RESTART_AFTER_MS = 30_000L
    }
}
