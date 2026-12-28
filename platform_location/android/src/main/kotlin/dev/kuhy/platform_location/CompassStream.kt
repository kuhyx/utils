package dev.kuhy.platform_location

import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.os.SystemClock
import android.view.Display
import io.flutter.plugin.common.EventChannel

/**
 * The `dev.kuhy/platform_location/compass` stream: how the phone is held, about
 * 50 times a second, until cancelled. Dart makes a heading of it (`headingOf`).
 * It ends at once on a phone without a compass.
 */
internal class CompassStream(private val ctx: Context) :
    EventChannel.StreamHandler, SensorEventListener {

    private val sensors = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val displays = ctx.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private var sink: EventChannel.EventSink? = null
    private var declination = 0.0
    private var declinationUntilMs = 0L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        // The second one does without a gyroscope, so it is less steady.
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            ?: sensors.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
            ?: return events.endOfStream()
        sink = events
        sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
    }

    override fun onCancel(arguments: Any?) = stop()

    override fun onSensorChanged(event: SensorEvent) {
        val matrix = FloatArray(9)
        // Some phones send more than the four values this takes.
        SensorManager.getRotationMatrixFromVector(matrix, event.values.copyOf(4))
        sink?.success(
            mapOf(
                "matrix" to matrix,
                // Surface.ROTATION_0 to ROTATION_270 are 0 to 3.
                "turns" to (displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: 0),
                "declination" to declination(),
            ),
        )
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit

    /** How far magnetic north is east of true north here; 0 until it is known. */
    private fun declination(): Double {
        val now = SystemClock.elapsedRealtime()
        if (now < declinationUntilMs) return declination
        declinationUntilMs = now + DECLINATION_MS
        val lm = Locations.locationManager(ctx)
        val at = try {
            Locations.candidates(ctx, lm).firstNotNullOfOrNull(lm::getLastKnownLocation)
        } catch (_: SecurityException) {
            null
        } ?: return declination
        declination = GeomagneticField(
            at.latitude.toFloat(),
            at.longitude.toFloat(),
            at.altitude.toFloat(),
            System.currentTimeMillis(),
        ).declination.toDouble()
        return declination
    }

    private fun stop() {
        sensors.unregisterListener(this)
        sink = null
    }

    private companion object {
        const val DECLINATION_MS = 10_000L
    }
}
