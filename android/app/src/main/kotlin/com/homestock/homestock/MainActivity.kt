package com.homestock.homestock

import android.os.Bundle
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Enable true modern edge-to-edge display (removes black bars at top notch & bottom gesture bar)
        WindowCompat.setDecorFitsSystemWindows(window, false)
    }
}
