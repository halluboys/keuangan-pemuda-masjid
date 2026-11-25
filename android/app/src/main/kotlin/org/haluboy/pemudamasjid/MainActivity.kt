package org.haluboy.pemudamasjid

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val downloads = PdfDownloads(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.haluboy.pemudamasjid/laporan")
            .setMethodCallHandler(downloads::handle)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        downloads.onPermission(code, results.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
    }
}
