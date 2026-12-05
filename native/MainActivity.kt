package com.rakib.mychat

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.Settings
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var ringtone: Ringtone? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mychat/sound")
            .setMethodCallHandler { call, result ->
                try {
                    handle(call, result)
                } catch (e: Exception) {
                    result.error("ERR", e.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mychat/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "apkPath" -> result.success(applicationInfo.sourceDir)
                    "isIgnoringBattery" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.M || pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "requestIgnoreBattery" -> {
                        try {
                            val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                            i.data = Uri.parse("package:$packageName")
                            startActivity(i)
                        } catch (e: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            } catch (_: Exception) {
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun arg(call: MethodCall, k: String): String = call.argument<String>(k) ?: ""

    private fun soundUri(type: String, value: String): Uri =
        if (type == "raw") Uri.parse("android.resource://$packageName/raw/$value")
        else Uri.parse(value)

    private fun nm() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "createChannel" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val attrs = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                    val ch = NotificationChannel(
                        arg(call, "id"), arg(call, "name"),
                        NotificationManager.IMPORTANCE_HIGH
                    )
                    ch.setSound(soundUri(arg(call, "type"), arg(call, "value")), attrs)
                    ch.enableVibration(true)
                    nm().createNotificationChannel(ch)
                }
                result.success(null)
            }
            "deleteChannel" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    nm().deleteNotificationChannel(arg(call, "id"))
                }
                result.success(null)
            }
            "preview" -> {
                ringtone?.stop()
                ringtone = RingtoneManager.getRingtone(
                    this, soundUri(arg(call, "type"), arg(call, "value"))
                )
                ringtone?.play()
                result.success(null)
            }
            "pickSystem" -> {
                val i = Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
                i.putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_NOTIFICATION)
                i.putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                i.putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                pending = result
                startActivityForResult(i, 101)
            }
            "pickFile" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.error("OLD", "এই সুবিধার জন্য Android 10 বা তার বেশি লাগবে", null)
                } else {
                    val i = Intent(Intent.ACTION_GET_CONTENT)
                    i.type = "audio/*"
                    i.addCategory(Intent.CATEGORY_OPENABLE)
                    pending = result
                    startActivityForResult(i, 102)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun queryName(uri: Uri): String? {
        contentResolver.query(uri, null, null, null, null)?.use { c ->
            val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (i >= 0 && c.moveToFirst()) return c.getString(i)
        }
        return null
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 101 && requestCode != 102) return
        val r = pending ?: return
        pending = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            r.success(null)
            return
        }
        try {
            if (requestCode == 101) {
                val u = data.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
                r.success(u?.toString())
            } else {
                val src = data.data
                if (src == null) {
                    r.success(null)
                    return
                }
                val name = "mychat_" + System.currentTimeMillis() + "_" + (queryName(src) ?: "sound.mp3")
                val values = ContentValues().apply {
                    put(MediaStore.Audio.Media.DISPLAY_NAME, name)
                    put(MediaStore.Audio.Media.MIME_TYPE, contentResolver.getType(src) ?: "audio/mpeg")
                    put(MediaStore.Audio.Media.IS_NOTIFICATION, true)
                    put(MediaStore.Audio.Media.RELATIVE_PATH, Environment.DIRECTORY_NOTIFICATIONS + "/MyChat")
                }
                val dest = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                if (dest == null) {
                    r.error("ERR", "ফাইল সেভ করা যায়নি", null)
                    return
                }
                contentResolver.openOutputStream(dest)!!.use { out ->
                    contentResolver.openInputStream(src)!!.use { it.copyTo(out) }
                }
                r.success(dest.toString())
            }
        } catch (e: Exception) {
            r.error("ERR", e.message, null)
        }
    }
}
