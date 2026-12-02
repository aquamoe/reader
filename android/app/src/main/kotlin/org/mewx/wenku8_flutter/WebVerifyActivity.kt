package org.mewx.wenku8_flutter

import android.app.Activity
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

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
            setPadding(dp(8), dp(6), dp(8), dp(6))
            minimumHeight = dp(52)
        }

        val closeBtn = Button(this).apply {
            text = "×"
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 22f)
            background = ColorDrawable(Color.TRANSPARENT)
            minimumWidth = dp(40)
            minWidth = dp(40)
            setPadding(dp(8), 0, dp(8), 0)
            setOnClickListener {
                setResult(RESULT_CANCELED)
                finish()
            }
        }

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(4), 0, dp(8), 0)
        }
        val titleView = TextView(this).apply {
            text = pageTitle
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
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
            minimumWidth = dp(40)
            minWidth = dp(40)
            setPadding(dp(8), 0, dp(8), 0)
            setOnClickListener { webView?.reload() }
        }

        val doneBtn = Button(this).apply {
            text = if (mode == "browse") "完成" else "完成并保存"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setBackgroundColor(accentColor)
            isAllCaps = false
            setPadding(dp(12), dp(6), dp(12), dp(6))
            setOnClickListener { finishWithResult(null) }
        }

        topBar.addView(closeBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        topBar.addView(titleCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        topBar.addView(refreshBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        topBar.addView(doneBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(36)))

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
                mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                val customUa = headers.entries.firstOrNull { it.key.equals("user-agent", ignoreCase = true) }?.value
                if (!customUa.isNullOrBlank()) {
                    userAgentString = customUa
                }
            }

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

                override fun onPageFinished(view: WebView?, url: String?) {
                    if (!url.isNullOrBlank()) {
                        urlLabel?.text = url
                    }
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
