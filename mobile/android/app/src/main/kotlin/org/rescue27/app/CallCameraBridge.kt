@file:Suppress("DEPRECATION")
package org.rescue27.app

import android.Manifest.permission.CAMERA
import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.hardware.camera2.*
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import java.io.ByteArrayOutputStream
import kotlin.math.abs

/** One unmirrored JPEG per packet. Images are never written to storage. */
internal class CallCameraBridge(
    activity: MainActivity, messenger: BinaryMessenger, mayPrompt: () -> Boolean
) : CallCapture(activity, messenger, "camera", CAMERA, REQUEST, "Frontkamera", mayPrompt) {
    companion object {
        const val REQUEST = 2731
        private const val JPEG_LIMIT = 32 * 1024
    }

    private var worker: HandlerThread? = null
    private var reader: ImageReader? = null
    private var device: CameraDevice? = null
    private var capture: CameraCaptureSession? = null

    @SuppressLint("MissingPermission")
    override fun open(run: Run) {
        val cameras = activity.getSystemService(CameraManager::class.java)!!
        val id = cameras.cameraIdList.firstOrNull {
            cameras.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) ==
                CameraCharacteristics.LENS_FACING_FRONT
        }
        if (id == null) {
            fail("camera", "Dieses Handy hat keine verfügbare Frontkamera.")
            return
        }
        val info = cameras.getCameraCharacteristics(id)
        val sizes = info.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)!!
            .getOutputSizes(ImageFormat.YUV_420_888)
        val size = sizes.filter { maxOf(it.width, it.height) <= 1920 }.minByOrNull {
            val long = maxOf(it.width, it.height)
            val short = minOf(it.width, it.height)
            abs(long - 320) + abs(short - 240) + if (short < 240) 600 else 0
        } ?: error("Keine geeignete Bildgröße.")
        val sensor = info.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        val fps = info.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?.filter { it.upper >= 7 && it.lower >= 6 }
            ?.minByOrNull { abs(it.upper - 8) * 2 + abs(it.lower - 7) }
        val images = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 3)
        reader = images
        val thread = HandlerThread("rescue27-front-camera")
        worker = thread
        thread.start()
        val pixels = CallPixels()
        val encoded = ByteArrayOutputStream(JPEG_LIMIT)
        var last = -1000L
        images.setOnImageAvailableListener({ source ->
            if (!run.active) return@setOnImageAvailableListener
            try {
                source.acquireLatestImage()?.use { image ->
                    val now = SystemClock.elapsedRealtime()
                    if (now - last < 130 || !run.active) return@use
                    last = now
                    // Display rotation has the opposite sign from the physical
                    // device angle. JPEG pixels are not preview-mirrored.
                    val display = activity.windowManager.defaultDisplay.rotation * 90
                    val rotation = (sensor + display) % 360
                    val packet = jpeg(image, pixels, encoded, rotation)
                    if (packet != null) run.offer(packet)
                }
            } catch (_: Exception) {
                if (run.active) run.error("camera", "Kamerabild nicht lesbar.")
            }
        }, Handler(thread.looper))

        cameras.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onOpened(camera: CameraDevice) {
                if (!run.active) {
                    camera.close()
                    return
                }
                device = camera
                try {
                    val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_RECORD)
                    request.addTarget(images.surface)
                    if (fps != null) request.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, fps)
                    camera.createCaptureSession(listOf(images.surface),
                        object : CameraCaptureSession.StateCallback() {
                            override fun onConfigured(session: CameraCaptureSession) {
                                if (!run.active) {
                                    session.close()
                                    return
                                }
                                capture = session
                                try {
                                    session.setRepeatingRequest(request.build(), null, main)
                                } catch (_: Exception) {
                                    fail("camera", "Frontkamera konnte nicht gestartet werden.")
                                }
                            }
                            override fun onConfigureFailed(session: CameraCaptureSession) {
                                session.close()
                                if (run.active) fail("camera", "Bildformat nicht verfügbar.")
                            }
                        }, main)
                } catch (_: Exception) {
                    fail("camera", "Frontkamera konnte nicht gestartet werden.")
                }
            }
            override fun onDisconnected(camera: CameraDevice) {
                camera.close()
                if (run.active) fail("camera", "Frontkamera wurde getrennt.")
            }
            override fun onError(camera: CameraDevice, error: Int) {
                camera.close()
                if (run.active) fail("camera", "Frontkamera belegt oder vom System gesperrt.")
            }
        }, main)
    }

    private fun jpeg(image: Image, pixels: CallPixels, stream: ByteArrayOutputStream, rotation: Int): ByteArray? {
        val planes = image.planes
        fun plane(i: Int) = planes[i].let { CallPixels.Plane(it.buffer, it.rowStride, it.pixelStride) }
        val crop = image.cropRect
        pixels.convert(plane(0), plane(1), plane(2), crop.left, crop.top,
            crop.width(), crop.height(), rotation)
        val bitmap = Bitmap.createBitmap(pixels.rgb, pixels.width, pixels.height, Bitmap.Config.ARGB_8888)
        return try {
            for (quality in intArrayOf(65, 45, 28)) {
                stream.reset()
                if (bitmap.compress(Bitmap.CompressFormat.JPEG, quality, stream) &&
                    stream.size() <= JPEG_LIMIT) return stream.toByteArray()
            }
            null
        } finally {
            bitmap.recycle()
        }
    }

    override fun close() {
        runCatching { capture?.close() }
        capture = null
        runCatching { device?.close() }
        device = null
        val images = reader
        val thread = worker
        reader = null
        worker = null
        runCatching { images?.setOnImageAvailableListener(null, null) }
        // Closing the reader invalidates all plane buffers. Finish work on
        // the image thread before releasing it, never on a concurrent reader.
        val posted = thread != null && thread.isAlive &&
            Handler(thread.looper).post { runCatching { images?.close() } }
        if (!posted) runCatching { images?.close() }
        thread?.quitSafely()
    }
}
