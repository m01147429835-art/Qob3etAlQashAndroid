package com.qob3etalqash.pos

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.print.PrintAttributes
import android.print.PrintManager
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import java.io.OutputStreamWriter

class MainActivity : Activity() {
    private lateinit var rootLayout: LinearLayout
    private lateinit var topInsetView: View
    private lateinit var bottomInsetView: View
    private lateinit var webView: WebView
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private var pendingSaveName = "backup.json"
    private var pendingSaveMime = "application/json"
    private var pendingSaveText: String? = null
    private var isDarkTheme = false
    private var backCallback: OnBackInvokedCallback? = null

    companion object {
        private const val OPEN_FILE = 4101
        private const val SAVE_FILE = 4102
        private const val HEADER_COLOR = "#7F1D1D"
        private const val LIGHT_BG_COLOR = "#F4F5F7"
        private const val DARK_BG_COLOR = "#0F172A"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        rootLayout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
            setBackgroundColor(Color.parseColor(HEADER_COLOR))
        }

        topInsetView = View(this).apply {
            setBackgroundColor(Color.parseColor(HEADER_COLOR))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0
            )
        }

        webView = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            setBackgroundColor(Color.parseColor(LIGHT_BG_COLOR))
        }

        bottomInsetView = View(this).apply {
            setBackgroundColor(Color.parseColor(LIGHT_BG_COLOR))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0
            )
        }

        rootLayout.addView(topInsetView)
        rootLayout.addView(webView)
        rootLayout.addView(bottomInsetView)
        setContentView(rootLayout)

        setupWindowInsets()
        applySystemBarAppearance(false)
        registerBackNavigation()

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = true
            allowContentAccess = true
            setSupportZoom(false)
        }

        webView.addJavascriptInterface(AndroidBridge(), "Android")

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?
            ): Boolean {
                val url = request?.url ?: return false
                // Keep local app assets inside WebView; ignore unexpected external redirects
                return url.scheme != "file" && url.scheme != "about" && url.scheme != "data" && url.scheme != "blob"
            }
        }

        webView.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                view: WebView?,
                callback: ValueCallback<Array<Uri>>?,
                params: FileChooserParams?
            ): Boolean {
                fileCallback?.onReceiveValue(null)
                fileCallback = callback
                // Use */* because many Android file managers misreport .json as octet-stream/text/plain
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                }
                return try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, OPEN_FILE)
                    true
                } catch (_: ActivityNotFoundException) {
                    fileCallback?.onReceiveValue(null)
                    fileCallback = null
                    Toast.makeText(this@MainActivity, "تعذر فتح منتقي الملفات", Toast.LENGTH_LONG).show()
                    false
                }
            }
        }

        webView.loadUrl("file:///android_asset/index.html")
    }

    private fun setupWindowInsets() {
        rootLayout.setOnApplyWindowInsetsListener { _, insets ->
            val top: Int
            val bottom: Int
            val left: Int
            val right: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bars = insets.getInsets(
                    WindowInsets.Type.systemBars() or
                        WindowInsets.Type.displayCutout() or
                        WindowInsets.Type.ime()
                )
                top = bars.top
                bottom = bars.bottom
                left = bars.left
                right = bars.right
            } else {
                @Suppress("DEPRECATION")
                top = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                bottom = insets.systemWindowInsetBottom
                @Suppress("DEPRECATION")
                left = insets.systemWindowInsetLeft
                @Suppress("DEPRECATION")
                right = insets.systemWindowInsetRight
            }

            topInsetView.layoutParams = topInsetView.layoutParams.apply { height = top }
            bottomInsetView.layoutParams = bottomInsetView.layoutParams.apply { height = bottom }
            rootLayout.setPadding(left, 0, right, 0)
            insets
        }
        rootLayout.requestApplyInsets()
    }

    private fun applySystemBarAppearance(dark: Boolean) {
        isDarkTheme = dark
        val bottomColor = Color.parseColor(if (dark) DARK_BG_COLOR else LIGHT_BG_COLOR)
        bottomInsetView.setBackgroundColor(bottomColor)
        webView.setBackgroundColor(bottomColor)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.let { controller ->
                // Always keep light (white) status bar icons on the dark red header
                controller.setSystemBarsAppearance(0, WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS)
                if (dark) {
                    controller.setSystemBarsAppearance(0, WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS)
                } else {
                    controller.setSystemBarsAppearance(
                        WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
                        WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                    )
                }
            }
        } else {
            @Suppress("DEPRECATION")
            window.statusBarColor = Color.parseColor(HEADER_COLOR)
            @Suppress("DEPRECATION")
            window.navigationBarColor = bottomColor
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                val flags = window.decorView.systemUiVisibility
                @Suppress("DEPRECATION")
                window.decorView.systemUiVisibility = if (dark) {
                    flags and View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR.inv()
                } else {
                    flags or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
                }
            }
        }
    }

    private fun registerBackNavigation() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            backCallback = OnBackInvokedCallback { handleBackNavigation() }
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                backCallback!!
            )
        }
    }

    private fun handleBackNavigation() {
        if (!::webView.isInitialized) {
            finish()
            return
        }
        webView.evaluateJavascript(
            "(function(){var m=document.getElementById('modalContainer');if(m&&!m.classList.contains('hidden')){if(window.closeModal)window.closeModal();return true;}return false;})()"
        ) { result ->
            if (result == "true") return@evaluateJavascript
            if (webView.canGoBack()) {
                webView.goBack()
            } else {
                finish()
            }
        }
    }

    inner class AndroidBridge {
        @JavascriptInterface
        fun saveTextFile(name: String, content: String, mime: String) {
            runOnUiThread {
                val safeName = name.ifBlank { "backup.json" }
                val safeMime = mime.ifBlank { "application/octet-stream" }
                pendingSaveName = safeName
                pendingSaveMime = safeMime
                pendingSaveText = content
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = safeMime
                    putExtra(Intent.EXTRA_TITLE, safeName)
                }
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, SAVE_FILE)
                } catch (_: ActivityNotFoundException) {
                    pendingSaveText = null
                    Toast.makeText(this@MainActivity, "تعذر فتح منتقي الحفظ", Toast.LENGTH_LONG).show()
                }
            }
        }

        @JavascriptInterface
        fun printPage(jobName: String?) {
            runOnUiThread {
                try {
                    val printManager = getSystemService(Context.PRINT_SERVICE) as? PrintManager
                    if (printManager == null) {
                        Toast.makeText(this@MainActivity, "خدمة الطباعة غير متاحة على هذا الجهاز", Toast.LENGTH_LONG).show()
                        return@runOnUiThread
                    }
                    val safeJobName = jobName?.takeIf { it.isNotBlank() } ?: getString(R.string.app_name)
                    val adapter = webView.createPrintDocumentAdapter(safeJobName)
                    val attributes = PrintAttributes.Builder()
                        .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                        .build()
                    printManager.print(safeJobName, adapter, attributes)
                } catch (_: Exception) {
                    Toast.makeText(this@MainActivity, "تعذر فتح نافذة الطباعة", Toast.LENGTH_LONG).show()
                }
            }
        }

        @JavascriptInterface
        fun setSystemBarTheme(dark: Boolean) {
            runOnUiThread {
                applySystemBarAppearance(dark)
            }
        }
    }

    @Deprecated("Deprecated in Android API; retained for broad device compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == OPEN_FILE) {
            val results = if (resultCode == RESULT_OK && data?.data != null) arrayOf(data.data!!) else null
            fileCallback?.onReceiveValue(results)
            fileCallback = null
        } else if (requestCode == SAVE_FILE) {
            if (resultCode == RESULT_OK && data?.data != null) {
                try {
                    contentResolver.openOutputStream(data.data!!)?.use { stream ->
                        OutputStreamWriter(stream, Charsets.UTF_8).use { it.write(pendingSaveText ?: "") }
                    }
                    Toast.makeText(this, "تم حفظ الملف", Toast.LENGTH_SHORT).show()
                } catch (_: Exception) {
                    Toast.makeText(this, "تعذر حفظ الملف", Toast.LENGTH_LONG).show()
                }
            }
            pendingSaveText = null
        }
    }

    @Deprecated("Deprecated in API 33; handled via OnBackInvokedCallback on API 33+")
    override fun onBackPressed() {
        handleBackNavigation()
    }

    override fun onResume() {
        super.onResume()
        if (::webView.isInitialized) webView.onResume()
    }

    override fun onPause() {
        if (::webView.isInitialized) webView.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && backCallback != null) {
            onBackInvokedDispatcher.unregisterOnBackInvokedCallback(backCallback!!)
            backCallback = null
        }
        fileCallback?.onReceiveValue(null)
        fileCallback = null
        pendingSaveText = null
        if (::webView.isInitialized) webView.destroy()
        super.onDestroy()
    }
}
