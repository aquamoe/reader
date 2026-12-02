package org.mewx.wenku8_flutter

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Message
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast

/**
 * Visible WebView activity allowing the user to complete manual verification,
 * CAPTCHA, login, or browse Legado RSS web pages and capture cookies/import links.
 */
class WebVerifyActivity : Activity() {
    private var webView: WebView? = null
    private var progressBar: ProgressBar? = null
    private var urlLabel: TextView? = null
    private var initialUrl: String = ""
    private var finishedWithResult = false
    private var lastCopiedText: String? = null

    companion object {
        const val EXTRA_URL = "url"
        const val EXTRA_TITLE = "title"
        const val EXTRA_HEADERS = "headers"
        const val EXTRA_INITIAL_COOKIE = "initialCookie"
        const val EXTRA_MODE = "mode"
        const val EXTRA_COOKIES = "cookies"
        const val EXTRA_USER_AGENT = "userAgent"
        const val EXTRA_FINAL_URL = "finalUrl"
        const val EXTRA_IMPORTED_URL = "importedUrl"

        private const val IMPORT_BRIDGE_JS = """
            (function() {
              if (window.__wenkuHooked) return;
              window.__wenkuHooked = true;
              var origOpen = window.open;
              window.open = function(url, target, features) {
                try {
                  var s = String(url || '').trim();
                  var low = s.toLowerCase();
                  if (low.indexOf('legado://') === 0 || low.indexOf('yuedu://') === 0) {
                    if (window.__wenkuImport) window.__wenkuImport.onImportUrl(s);
                    return null;
                  }
                } catch (e) {}
                return origOpen ? origOpen.apply(this, arguments) : null;
              };
              if (navigator.clipboard && navigator.clipboard.writeText) {
                var origWrite = navigator.clipboard.writeText.bind(navigator.clipboard);
                navigator.clipboard.writeText = function(text) {
                  try {
                    if (window.__wenkuImport && text) window.__wenkuImport.onCopyText(String(text));
                  } catch (e) {}
                  return origWrite(text).catch(function() { return Promise.resolve(); });
                };
              }
            })();
        """
    }

    private inner class ImportJsBridge {
        @JavascriptInterface
        fun onImportUrl(url: String?) {
            val clean = url?.trim().orEmpty()
            if (clean.isEmpty()) return
            runOnUiThread {
                finishWithResult(clean)
            }
        }

        @JavascriptInterface
        fun onCopyText(text: String?) {
            val clean = text?.trim().orEmpty()
            if (clean.isEmpty()) return
            lastCopiedText = clean
            runOnUiThread {
                runCatching {
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    cm?.setPrimaryClip(ClipData.newPlainText("legado", clean))
                }
                val low = clean.lowercase()
                if (low.startsWith("legado://") ||
                    low.startsWith("yuedu://") ||
                    low.startsWith("http://") ||
                    low.startsWith("https://") ||
                    clean.startsWith("[") ||
                    clean.startsWith("{")
                ) {
                    Toast.makeText(
                        this@WebVerifyActivity,
                        "已捕获复制内容，可点右上角「导入剪贴板」",
                        Toast.LENGTH_SHORT,
                    ).show()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val url = intent.getStringExtra(EXTRA_URL)?.trim().orEmpty()
        if (!url.startsWith("http://", ignoreCase = true) && !url.startsWith("https://", ignoreCase = true)) {
            setResult(RESULT_CANCELED)
            finish()
            return
        }
        initialUrl = url
        val pageTitle = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: "网页验证"
        val mode = intent.getStringExtra(EXTRA_MODE)?.trim() ?: "verify"
        val initialCookie = intent.getStringExtra(EXTRA_INITIAL_COOKIE)
        @Suppress("UNCHECKED_CAST", "DEPRECATION")
        val headers = (intent.getSerializableExtra(EXTRA_HEADERS) as? HashMap<String, String>) ?: hashMapOf()

        val night = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val bgColor = if (night) Color.parseColor("#141416") else Color.parseColor("#FAF9F6")
        val barColor = if (night) Color.parseColor("#1E1E22") else Color.parseColor("#FFFFFF")
        val textColor = if (night) Color.parseColor("#F2F2F4") else Color.parseColor("#1A1A1D")
        val subColor = if (night) Color.parseColor("#A0A0AA") else Color.parseColor("#666670")
        val accentColor = if (night) Color.parseColor("#6EA8FE") else Color.parseColor("#2B5F9E")
        val secondaryBtnColor = if (night) Color.parseColor("#2B2B32") else Color.parseColor("#ECECF0")

        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            setBackgroundColor(bgColor)
        }

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(barColor)
            setPadding(dp(6), dp(6), dp(8), dp(6))
            minimumHeight = dp(52)
        }

        val closeBtn = Button(this).apply {
            text = "×"
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 22f)
            background = ColorDrawable(Color.TRANSPARENT)
            minimumWidth = dp(36)
            minWidth = dp(36)
            setPadding(dp(6), 0, dp(6), 0)
            setOnClickListener {
                setResult(RESULT_CANCELED)
                finish()
            }
        }

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(4), 0, dp(6), 0)
        }
        val titleView = TextView(this).apply {
            text = pageTitle
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val subtitleView = TextView(this).apply {
            text = url
            setTextColor(subColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.MIDDLE
        }.also { urlLabel = it }
        titleCol.addView(titleView)
        titleCol.addView(subtitleView)

        val refreshBtn = Button(this).apply {
            text = "↻"
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            background = ColorDrawable(Color.TRANSPARENT)
            minimumWidth = dp(36)
            minWidth = dp(36)
            setPadding(dp(6), 0, dp(6), 0)
            setOnClickListener { webView?.reload() }
        }

        val importClipBtn = if (mode == "browse") {
            Button(this).apply {
                text = "导入剪贴板"
                setTextColor(textColor)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setBackgroundColor(secondaryBtnColor)
                isAllCaps = false
                setPadding(dp(10), dp(4), dp(10), dp(4))
                setOnClickListener { importFromClipboard() }
            }
        } else null

        val doneBtn = Button(this).apply {
            text = if (mode == "browse") "完成" else "完成并保存"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setBackgroundColor(accentColor)
            isAllCaps = false
            setPadding(dp(10), dp(4), dp(10), dp(4))
            setOnClickListener { finishWithResult(null) }
        }

        topBar.addView(closeBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        topBar.addView(titleCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        topBar.addView(refreshBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        if (importClipBtn != null) {
            val lp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(34)).apply {
                marginEnd = dp(6)
            }
            topBar.addView(importClipBtn, lp)
        }
        topBar.addView(doneBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(34)))

        val progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            visibility = View.VISIBLE
        }.also { progressBar = it }

        val web = WebView(this).apply {
            val cookieManager = CookieManager.getInstance()
            cookieManager.setAcceptCookie(true)
            cookieManager.setAcceptThirdPartyCookies(this, true)

            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                @Suppress("DEPRECATION")
                databaseEnabled = true
                useWideViewPort = true
                loadWithOverviewMode = true
                builtInZoomControls = true
                displayZoomControls = false
                javaScriptCanOpenWindowsAutomatically = true
                setSupportMultipleWindows(true)
                mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                val customUa = headers.entries.firstOrNull { it.key.equals("user-agent", ignoreCase = true) }?.value
                if (!customUa.isNullOrBlank()) {
                    userAgentString = customUa
                }
            }

            addJavascriptInterface(ImportJsBridge(), "__wenkuImport")

            if (!initialCookie.isNullOrBlank()) {
                for (pair in initialCookie.split(';')) {
                    val trimmed = pair.trim()
                    if (trimmed.contains('=')) {
                        cookieManager.setCookie(url, trimmed)
                    }
                }
                cookieManager.flush()
            }

            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView?, newProgress: Int) {
                    progressBar?.progress = newProgress
                    progressBar?.visibility = if (newProgress >= 100) View.GONE else View.VISIBLE
                }

                override fun onReceivedTitle(view: WebView?, title: String?) {
                    if (!title.isNullOrBlank() && mode == "browse") {
                        titleView.text = title
                    }
                }

                override fun onCreateWindow(
                    view: WebView?,
                    isDialog: Boolean,
                    isUserGesture: Boolean,
                    resultMsg: Message?,
                ): Boolean {
                    val transport = resultMsg?.obj as? WebView.WebViewTransport ?: return false
                    val helper = WebView(this@WebVerifyActivity).apply {
                        webViewClient = object : WebViewClient() {
                            override fun shouldOverrideUrlLoading(v: WebView?, req: WebResourceRequest?): Boolean {
                                val uri = req?.url ?: return false
                                return handlePopupUri(this@apply, uri)
                            }

                            @Suppress("DEPRECATION")
                            @Deprecated("Deprecated in Java")
                            override fun shouldOverrideUrlLoading(v: WebView?, targetUrl: String?): Boolean {
                                val uri = targetUrl?.let { runCatching { Uri.parse(it) }.getOrNull() } ?: return false
                                return handlePopupUri(this@apply, uri)
                            }
                        }
                    }
                    transport.webView = helper
                    resultMsg.sendToTarget()
                    return true
                }
            }

            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                    val target = request?.url ?: return false
                    return handleCustomUri(target)
                }

                @Suppress("DEPRECATION")
                @Deprecated("Deprecated in Java")
                override fun shouldOverrideUrlLoading(view: WebView?, url: String?): Boolean {
                    val parsed = url?.let { runCatching { Uri.parse(it) }.getOrNull() } ?: return false
                    return handleCustomUri(parsed)
                }

                override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                    view?.evaluateJavascript(IMPORT_BRIDGE_JS, null)
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    if (!url.isNullOrBlank()) {
                        urlLabel?.text = url
                    }
                    view?.evaluateJavascript(IMPORT_BRIDGE_JS, null)
                    CookieManager.getInstance().flush()
                }
            }

            val extraHeaders = linkedMapOf<String, String>()
            for ((k, v) in headers) {
                if (!k.equals("user-agent", ignoreCase = true) && !k.equals("cookie", ignoreCase = true)) {
                    extraHeaders[k] = v
                }
            }
            if (extraHeaders.isEmpty()) loadUrl(url) else loadUrl(url, extraHeaders)
        }.also { webView = it }

        root.addView(topBar, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(progress, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3)))
        root.addView(web, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(root)
    }

    private fun handlePopupUri(helper: WebView, uri: Uri): Boolean {
        val scheme = uri.scheme?.lowercase()
        if (scheme == "legado" || scheme == "yuedu") {
            finishWithResult(uri.toString())
            helper.destroy()
            return true
        }
        if (scheme == "http" || scheme == "https") {
            webView?.loadUrl(uri.toString())
            helper.destroy()
            return true
        }
        helper.destroy()
        return true
    }

    private fun importFromClipboard() {
        val clipText = runCatching {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            cm?.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString()?.trim()
        }.getOrNull()
        val candidate = clipText?.takeIf { it.isNotEmpty() } ?: lastCopiedText?.trim().orEmpty()
        val low = candidate.lowercase()
        if (low.startsWith("legado://") ||
            low.startsWith("yuedu://") ||
            low.startsWith("http://") ||
            low.startsWith("https://") ||
            candidate.startsWith("[") ||
            candidate.startsWith("{")
        ) {
            finishWithResult(candidate)
        } else {
            Toast.makeText(this, "剪贴板中未检测到书源链接或 JSON", Toast.LENGTH_SHORT).show()
        }
    }

    private fun handleCustomUri(uri: Uri): Boolean {
        val scheme = uri.scheme?.lowercase() ?: return false
        if (scheme == "legado" || scheme == "yuedu") {
            finishWithResult(uri.toString())
            return true
        }
        if (scheme == "http" || scheme == "https") {
            return false
        }
        // Ignore unknown external app schemes so verification stays in-app.
        return true
    }

    private fun collectMergedCookies(currentUrl: String?): String {
        val cookieManager = CookieManager.getInstance()
        cookieManager.flush()
        val urls = linkedSetOf<String>()
        if (initialUrl.isNotBlank()) urls.add(initialUrl)
        if (!currentUrl.isNullOrBlank()) urls.add(currentUrl)
        for (candidate in urls.toList()) {
            runCatching {
                val parsed = Uri.parse(candidate)
                val host = parsed.host
                val scheme = parsed.scheme ?: "https"
                if (!host.isNullOrBlank()) {
                    urls.add("$scheme://$host/")
                    val parts = host.split('.')
                    if (parts.size >= 2) {
                        val rootHost = "${parts[parts.size - 2]}.${parts[parts.size - 1]}"
                        urls.add("$scheme://$rootHost/")
                    }
                }
            }
        }
        val merged = linkedMapOf<String, String>()
        for (u in urls) {
            val raw = runCatching { cookieManager.getCookie(u) }.getOrNull() ?: continue
            for (part in raw.split(';')) {
                val trimmed = part.trim()
                val eq = trimmed.indexOf('=')
                if (eq > 0) {
                    val name = trimmed.substring(0, eq).trim()
                    val value = trimmed.substring(eq + 1).trim()
                    if (name.isNotEmpty()) merged[name] = value
                }
            }
        }
        return merged.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    private fun finishWithResult(importedUrl: String?) {
        if (finishedWithResult) return
        finishedWithResult = true
        val currentUrl = webView?.url ?: initialUrl
        val userAgent = runCatching { webView?.settings?.userAgentString }.getOrNull().orEmpty()
        val cookies = collectMergedCookies(currentUrl)
        val data = Intent().apply {
            putExtra(EXTRA_COOKIES, cookies)
            putExtra(EXTRA_USER_AGENT, userAgent)
            putExtra(EXTRA_FINAL_URL, currentUrl)
            if (!importedUrl.isNullOrBlank()) {
                putExtra(EXTRA_IMPORTED_URL, importedUrl)
            }
        }
        setResult(RESULT_OK, data)
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        val web = webView
        if (web != null && web.canGoBack()) {
            web.goBack()
        } else {
            @Suppress("DEPRECATION")
            super.onBackPressed()
        }
    }

    override fun onDestroy() {
        webView?.let { w ->
            (w.parent as? ViewGroup)?.removeView(w)
            w.stopLoading()
            w.destroy()
        }
        webView = null
        super.onDestroy()
    }
}
