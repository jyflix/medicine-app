package com.jyflix.pharmacy

import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The one window of the app. It can ring for new work, and keep the phone from falling asleep. */
class MainActivity : FlutterActivity() {
    private var bell: MediaPlayer? = null

    /** The other side of it is lib/core/services/bell.dart. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pharmacy/bell")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ring" -> result.success(ring())
                    "stayAwake" -> {
                        stayAwake(call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        bell?.release()
        bell = null
        super.onDestroy()
    }

    /** Rings as loud as the phone's notifications are. False when those are on silent. */
    private fun ring(): Boolean {
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        if (audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0) return false
        val asNotification = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        bell?.release()
        bell = MediaPlayer.create(this, R.raw.new_work, asNotification, audio.generateAudioSessionId())
        bell?.start()
        return bell != null
    }

    private fun stayAwake(on: Boolean) {
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (on) window.addFlags(flag) else window.clearFlags(flag)
    }
}
