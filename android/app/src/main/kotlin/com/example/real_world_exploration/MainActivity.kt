package com.example.real_world_exploration

import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tabi/day_share")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "installed" -> {
                            val packages = call.argument<List<String>>("packages") ?: emptyList()
                            result.success(packages.firstOrNull { isInstalled(it) })
                        }
                        "send" -> {
                            val paths = call.argument<List<String>>("paths") ?: emptyList()
                            val mime = call.argument<String>("mimeType") ?: "*/*"
                            val text = call.argument<String>("text")
                            val target = call.argument<String>("package")
                            val title = call.argument<String>("title") ?: "Share"
                            send(paths, mime, text, target, title)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("share_failed", e.message, null)
                }
            }
    }

    private fun isInstalled(name: String): Boolean = try {
        if (Build.VERSION.SDK_INT >= 33) {
            packageManager.getPackageInfo(name, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(name, 0)
        }
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** Hands the files to another app as they are (no copies). */
    private fun send(paths: List<String>, mime: String, text: String?, target: String?, title: String) {
        val authority = "$packageName.dayshare"
        val uris = ArrayList<Uri>(paths.map { FileProvider.getUriForFile(this, authority, File(it)) })
        val intent = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE).apply {
            type = mime
            if (uris.size == 1) putExtra(Intent.EXTRA_STREAM, uris[0])
            else putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            if (!text.isNullOrEmpty()) putExtra(Intent.EXTRA_TEXT, text)
            if (uris.isNotEmpty()) {
                val clip = ClipData.newRawUri(null, uris[0])
                for (i in 1 until uris.size) clip.addItem(ClipData.Item(uris[i]))
                clipData = clip
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (target != null) {
            intent.setPackage(target)
            startActivity(intent)
        } else {
            val chooser = Intent.createChooser(intent, title)
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(chooser)
        }
    }
}
