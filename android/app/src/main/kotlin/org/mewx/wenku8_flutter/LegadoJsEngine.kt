package org.mewx.wenku8_flutter

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Base64
import android.webkit.CookieManager
import android.widget.Toast
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import org.jsoup.select.Elements
import org.mozilla.javascript.Context as RhinoContext
import org.mozilla.javascript.NativeArray
import org.mozilla.javascript.NativeObject
import org.mozilla.javascript.Scriptable
import org.mozilla.javascript.ScriptableObject
import org.mozilla.javascript.Undefined
import org.mozilla.javascript.Wrapper
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.Charset
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.zip.GZIPInputStream
import java.util.zip.InflaterInputStream
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Mozilla Rhino based Legado 3.0 JavaScript engine providing `java`, `source`,
 * `cookie`, `cache`, `book`, `chapter`, `result`, `baseUrl`, `key`, `page`, `src`.
 */
class LegadoJsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var appContext: Context
    private var channel: MethodChannel? = null
    private val io = Executors.newFixedThreadPool(4)
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "org.mewx.wenku8/legado_js").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        io.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "evalJs") {
            result.notImplemented()
            return
        }
        val script = call.argument<String>("script") ?: ""
        val jsLib = call.argument<String>("jsLib") ?: ""
        val rawResult = call.argument<Any?>("result")
        val resultIsHtml = call.argument<Boolean>("resultIsHtml") == true
        val baseUrl = call.argument<String>("baseUrl") ?: ""
        val key = call.argument<String>("key")
        val page = (call.argument<Number>("page"))?.toInt() ?: 1
        val title = call.argument<String>("title")
        val sourceMap = call.argument<Map<*, *>>("source")
        val bookMap = call.argument<Map<*, *>>("book")
        val chapterMap = call.argument<Map<*, *>>("chapter")
        val varsMap = call.argument<Map<*, *>>("vars")
        val cookiesMap = call.argument<Map<*, *>>("cookies")

        io.execute {
            val outcome = runCatching {
                LegadoJsRunner.eval(
                    appContext = appContext,
                    script = script,
                    jsLib = jsLib,
                    rawResult = rawResult,
                    resultIsHtml = resultIsHtml,
                    baseUrl = baseUrl,
                    key = key,
                    page = page,
                    title = title,
                    sourceMap = sourceMap,
                    bookMap = bookMap,
                    chapterMap = chapterMap,
                    varsMap = varsMap,
                    cookiesMap = cookiesMap,
                )
            }
            mainHandler.post {
                outcome.onSuccess { payload ->
                    result.success(payload)
                }.onFailure { err ->
                    result.success(
                        mapOf(
                            "value" to null,
                            "vars" to emptyMap<String, String>(),
                            "cookieUpdates" to emptyMap<String, String>(),
                            "error" to (err.message ?: err.toString()),
                        )
                    )
                }
            }
        }
    }
}

internal object LegadoJsCacheMemory {
    val store = ConcurrentHashMap<String, String>()
}

private object LegadoJsRunner {
    fun eval(
        appContext: Context,
        script: String,
        jsLib: String,
        rawResult: Any?,
        resultIsHtml: Boolean,
        baseUrl: String,
        key: String?,
        page: Int,
        title: String?,
        sourceMap: Map<*, *>?,
        bookMap: Map<*, *>?,
        chapterMap: Map<*, *>?,
        varsMap: Map<*, *>?,
        cookiesMap: Map<*, *>?,
    ): Map<String, Any?> {
        val vars = linkedMapOf<String, String>()
        varsMap?.forEach { (k, v) ->
            val ks = k?.toString() ?: ""
            if (ks.isNotEmpty() && v != null) vars[ks] = v.toString()
        }
        val cookieUpdates = linkedMapOf<String, String>()
        val seedCookies = linkedMapOf<String, String>()
        cookiesMap?.forEach { (k, v) ->
            val ks = k?.toString() ?: ""
            if (ks.isNotEmpty() && v != null) seedCookies[ks] = v.toString()
        }

        val sourceBridge = LegadoJsSourceBridge(appContext, sourceMap)
        val cookieBridge = LegadoJsCookieBridge(seedCookies, cookieUpdates)
        val cacheBridge = LegadoJsCacheBridge(appContext)
        val bookBridge = LegadoJsBookBridge(bookMap, vars)
        val chapterBridge = LegadoJsChapterBridge(chapterMap, vars)
        val javaBridge = LegadoJsJavaBridge(
            appContext = appContext,
            baseUrl = baseUrl,
            initialRaw = rawResult,
            vars = vars,
            sourceBridge = sourceBridge,
            cookieBridge = cookieBridge,
        )

        val jsResultValue: Any? = when {
            resultIsHtml && rawResult is String && rawResult.trimStart().startsWith("<") -> {
                runCatching {
                    val doc = Jsoup.parse(rawResult, baseUrl)
                    val trimmed = rawResult.trimStart()
                    if (trimmed.startsWith("<!", ignoreCase = true) ||
                        trimmed.startsWith("<html", ignoreCase = true)
                    ) doc else doc.body()
                }.getOrDefault(rawResult)
            }
            rawResult is Map<*, *> && rawResult.containsKey("__html") -> {
                val html = rawResult["__html"]?.toString() ?: ""
                runCatching {
                    val doc = Jsoup.parseBodyFragment(html, baseUrl)
                    doc.body().children().firstOrNull() ?: doc.body()
                }.getOrDefault(html)
            }
            else -> rawResult
        }

        val rhino = RhinoContext.enter()
        return try {
            rhino.optimizationLevel = -1
            rhino.languageVersion = RhinoContext.VERSION_ES6
            val scope: ScriptableObject = rhino.initStandardObjects()

            ScriptableObject.putProperty(scope, "java", RhinoContext.javaToJS(javaBridge, scope))
            ScriptableObject.putProperty(scope, "source", RhinoContext.javaToJS(sourceBridge, scope))
            ScriptableObject.putProperty(scope, "cookie", RhinoContext.javaToJS(cookieBridge, scope))
            ScriptableObject.putProperty(scope, "cache", RhinoContext.javaToJS(cacheBridge, scope))
            ScriptableObject.putProperty(scope, "book", RhinoContext.javaToJS(bookBridge, scope))
            ScriptableObject.putProperty(scope, "chapter", RhinoContext.javaToJS(chapterBridge, scope))
            ScriptableObject.putProperty(scope, "baseUrl", baseUrl)
            ScriptableObject.putProperty(scope, "key", key ?: "")
            ScriptableObject.putProperty(scope, "page", page)
            ScriptableObject.putProperty(scope, "title", title ?: "")
            ScriptableObject.putProperty(scope, "result", RhinoContext.javaToJS(jsResultValue, scope))
            ScriptableObject.putProperty(
                scope,
                "src",
                RhinoContext.javaToJS(rawResult?.toString() ?: "", scope),
            )

            // Provide a minimal JS console stub so scripts calling console.log don't crash.
            rhino.evaluateString(
                scope,
                "var console = console || { log: function(){}, warn: function(){}, error: function(){}, info: function(){} };",
                "console_shim",
                1,
                null,
            )

            if (jsLib.isNotBlank()) {
                runCatching {
                    rhino.evaluateString(scope, jsLib, "jsLib", 1, null)
                }
            }

            val evaluated = if (script.isBlank()) {
                null
            } else {
                rhino.evaluateString(scope, script, "legado_rule", 1, null)
            }

            val exported = convertToDart(evaluated)
            mapOf(
                "value" to exported,
                "vars" to vars,
                "cookieUpdates" to cookieUpdates,
                "error" to null,
            )
        } finally {
            RhinoContext.exit()
        }
    }

    private fun convertToDart(raw: Any?): Any? {
        if (raw == null || raw is Undefined) return null
        val value = if (raw is Wrapper) raw.unwrap() else raw
        if (value == null || value is Undefined) return null

        return when (value) {
            is String -> value
            is Boolean -> value
            is Int, is Long -> value
            is Number -> {
                val d = value.toDouble()
                if (d % 1.0 == 0.0 && d >= Int.MIN_VALUE && d <= Int.MAX_VALUE) d.toInt() else d
            }
            is CharSequence -> value.toString()
            is Document -> mapOf("__html" to value.outerHtml())
            is Element -> mapOf("__html" to value.outerHtml())
            is Elements -> value.map { mapOf("__html" to it.outerHtml()) }
            is ByteArray -> String(value, Charsets.UTF_8)
            is NativeArray -> {
                val len = value.length.toInt()
                val out = ArrayList<Any?>(len)
                for (i in 0 until len) {
                    out.add(convertToDart(value.get(i, value)))
                }
                out
            }
            is Collection<*> -> value.map { convertToDart(it) }
            is Array<*> -> value.map { convertToDart(it) }
            is NativeObject -> {
                val out = linkedMapOf<String, Any?>()
                for (id in value.ids) {
                    val k = id?.toString() ?: continue
                    out[k] = convertToDart(ScriptableObject.getProperty(value, k))
                }
                out
            }
            is Scriptable -> {
                val out = linkedMapOf<String, Any?>()
                for (id in value.ids) {
                    val k = id?.toString() ?: continue
                    out[k] = convertToDart(value.get(k, value))
                }
                out
            }
            is Map<*, *> -> {
                val out = linkedMapOf<String, Any?>()
                for ((k, v) in value) {
                    if (k != null) out[k.toString()] = convertToDart(v)
                }
                out
            }
            else -> value.toString()
        }
    }
}

class LegadoJsSourceBridge(
    private val context: Context,
    sourceMap: Map<*, *>?,
) {
    @JvmField val bookSourceUrl: String = sourceMap?.get("bookSourceUrl")?.toString() ?: ""
    @JvmField val bookSourceName: String = sourceMap?.get("bookSourceName")?.toString() ?: ""
    @JvmField val bookSourceGroup: String = sourceMap?.get("bookSourceGroup")?.toString() ?: ""
    @JvmField val bookSourceComment: String = sourceMap?.get("bookSourceComment")?.toString() ?: ""
    @JvmField val loginUrl: String = sourceMap?.get("loginUrl")?.toString() ?: ""
    @JvmField val header: String = sourceMap?.get("header")?.toString() ?: ""
    @JvmField val jsLib: String = sourceMap?.get("jsLib")?.toString() ?: ""

    private val prefs = context.getSharedPreferences("legado_source_vars", Context.MODE_PRIVATE)
    private val safeKey = bookSourceUrl.trimEnd('/')

    fun getKey(): String = bookSourceUrl
    fun getTag(): String = bookSourceName

    fun getVariable(): String = prefs.getString("var:$safeKey", "") ?: ""
    fun setVariable(variable: String?) {
        prefs.edit().putString("var:$safeKey", variable ?: "").apply()
    }

    fun getLoginHeader(): String = prefs.getString("loginHeader:$safeKey", "") ?: ""
    fun putLoginHeader(header: String?) {
        prefs.edit().putString("loginHeader:$safeKey", header ?: "").apply()
    }
    fun removeLoginHeader() {
        prefs.edit().remove("loginHeader:$safeKey").apply()
    }
    fun getLoginHeaderMap(): Map<String, String> = parseJsonOrHeaderMap(getLoginHeader())

    fun getLoginInfo(): String = prefs.getString("loginInfo:$safeKey", "") ?: ""
    fun getLoginInfoMap(): Map<String, String> = parseJsonOrHeaderMap(getLoginInfo())
    fun putLoginInfo(info: String?) {
        prefs.edit().putString("loginInfo:$safeKey", info ?: "").apply()
    }

    fun getHeaderMap(): Map<String, String> = parseJsonOrHeaderMap(header)

    private fun parseJsonOrHeaderMap(raw: String): Map<String, String> {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return emptyMap()
        if (trimmed.startsWith("{")) {
            runCatching {
                val obj = JSONObject(trimmed)
                val map = linkedMapOf<String, String>()
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    if (!obj.isNull(k)) map[k] = obj.optString(k)
                }
                return map
            }
        }
        val map = linkedMapOf<String, String>()
        for (line in trimmed.split('\r', '\n')) {
            val sep = line.indexOf(':')
            if (sep > 0) {
                val k = line.substring(0, sep).trim()
                val v = line.substring(sep + 1).trim()
                if (k.isNotEmpty()) map[k] = v
            }
        }
        return map
    }
}

class LegadoJsCookieBridge(
    private val seedCookies: MutableMap<String, String>,
    private val updates: MutableMap<String, String>,
) {
    private val manager = runCatching { CookieManager.getInstance() }.getOrNull()

    fun getCookie(tag: String?): String {
        val url = tag?.trim().orEmpty()
        if (url.isEmpty()) return ""
        val keyHost = runCatching { URI(url).host?.lowercase() }.getOrNull()
        val fromUpdates = updates[url] ?: keyHost?.let { updates[it] }
        if (!fromUpdates.isNullOrEmpty()) return fromUpdates
        val fromSeed = seedCookies[url] ?: keyHost?.let { seedCookies[it] }
        if (!fromSeed.isNullOrEmpty()) return fromSeed
        return runCatching { manager?.getCookie(url) }.getOrNull().orEmpty()
    }

    fun getCookie(tag: String?, key: String?): String {
        val k = key?.trim().orEmpty()
        if (k.isEmpty()) return ""
        val all = getCookie(tag)
        for (part in all.split(';')) {
            val trimmed = part.trim()
            val eq = trimmed.indexOf('=')
            if (eq > 0 && trimmed.substring(0, eq).trim() == k) {
                return trimmed.substring(eq + 1).trim()
            }
        }
        return ""
    }

    fun setCookie(url: String?, cookie: String?) {
        val target = url?.trim().orEmpty()
        val value = cookie?.trim().orEmpty()
        if (target.isEmpty()) return
        updates[target] = value
        runCatching {
            val cm = manager ?: return@runCatching
            for (pair in value.split(';')) {
                val t = pair.trim()
                if (t.contains('=')) cm.setCookie(target, t)
            }
            cm.flush()
        }
    }

    fun replaceCookie(url: String?, cookie: String?) = setCookie(url, cookie)

    fun removeCookie(url: String?) {
        val target = url?.trim().orEmpty()
        if (target.isEmpty()) return
        updates[target] = ""
        seedCookies.remove(target)
    }
}

class LegadoJsCacheBridge(context: Context) {
    private val prefs = context.getSharedPreferences("legado_js_cache", Context.MODE_PRIVATE)

    fun get(key: String?): String? {
        val k = key ?: return null
        val exp = prefs.getLong("exp:$k", 0L)
        if (exp > 0L && System.currentTimeMillis() > exp) {
            delete(k)
            return null
        }
        return prefs.getString("val:$k", null)
    }

    fun put(key: String?, value: Any?) = put(key, value, 0)

    fun put(key: String?, value: Any?, saveTime: Int) {
        val k = key ?: return
        val editor = prefs.edit().putString("val:$k", value?.toString() ?: "")
        if (saveTime > 0) {
            editor.putLong("exp:$k", System.currentTimeMillis() + saveTime * 1000L)
        } else {
            editor.remove("exp:$k")
        }
        editor.apply()
    }

    fun delete(key: String?) {
        val k = key ?: return
        prefs.edit().remove("val:$k").remove("exp:$k").apply()
    }

    fun getMemory(key: String?): String? = key?.let { LegadoJsCacheMemory.store[it] }
    fun putMemory(key: String?, value: Any?) {
        if (key != null) {
            if (value == null) LegadoJsCacheMemory.store.remove(key)
            else LegadoJsCacheMemory.store[key] = value.toString()
        }
    }
}

class LegadoJsBookBridge(
    bookMap: Map<*, *>?,
    private val vars: MutableMap<String, String>,
) {
    @JvmField var name: String = bookMap?.get("name")?.toString() ?: ""
    @JvmField var author: String = bookMap?.get("author")?.toString() ?: ""
    @JvmField var bookUrl: String = bookMap?.get("bookUrl")?.toString() ?: ""
    @JvmField var tocUrl: String = bookMap?.get("tocUrl")?.toString() ?: ""
    @JvmField var origin: String = bookMap?.get("origin")?.toString() ?: ""

    fun getVariable(key: String?): String = key?.let { vars[it] } ?: ""
    fun putVariable(key: String?, value: Any?) {
        if (key != null) vars[key] = value?.toString() ?: ""
    }
}

class LegadoJsChapterBridge(
    chapterMap: Map<*, *>?,
    private val vars: MutableMap<String, String>,
) {
    @JvmField var title: String = chapterMap?.get("title")?.toString() ?: ""
    @JvmField var url: String = chapterMap?.get("url")?.toString() ?: ""
    @JvmField var index: Int = (chapterMap?.get("index") as? Number)?.toInt() ?: 0

    fun getVariable(key: String?): String = key?.let { vars[it] } ?: ""
    fun putVariable(key: String?, value: Any?) {
        if (key != null) vars[key] = value?.toString() ?: ""
    }
}

class LegadoJsResponse(
    private val bodyStr: String,
    private val codeInt: Int,
    private val urlStr: String,
    private val headerMap: Map<String, String>,
) {
    fun body(): String = bodyStr
    fun code(): Int = codeInt
    fun url(): String = urlStr
    fun headers(): Map<String, String> = headerMap
    fun header(name: String?): String? {
        val target = name?.trim()?.lowercase() ?: return null
        return headerMap.entries.firstOrNull { it.key.lowercase() == target }?.value
    }
    override fun toString(): String = bodyStr
}

class LegadoJsSymmetricCrypto(
    private val transformation: String,
    key: Any?,
    iv: Any?,
) {
    private val keyBytes = toBytes(key)
    private val ivBytes = toBytes(iv)

    private fun toBytes(v: Any?): ByteArray? = when (v) {
        null -> null
        is ByteArray -> v
        is String -> v.toByteArray(Charsets.UTF_8)
        else -> v.toString().toByteArray(Charsets.UTF_8)
    }

    private fun initCipher(mode: Int): Cipher {
        val algo = transformation.substringBefore('/')
        val keySpec = SecretKeySpec(keyBytes ?: ByteArray(0), algo)
        val cipher = Cipher.getInstance(transformation)
        if (ivBytes != null && ivBytes.isNotEmpty() && !transformation.contains("/ECB/", ignoreCase = true)) {
            cipher.init(mode, keySpec, IvParameterSpec(ivBytes))
        } else {
            cipher.init(mode, keySpec)
        }
        return cipher
    }

    fun encryptBase64(data: Any?): String {
        val bytes = toBytes(data) ?: ByteArray(0)
        val encrypted = initCipher(Cipher.ENCRYPT_MODE).doFinal(bytes)
        return Base64.encodeToString(encrypted, Base64.NO_WRAP)
    }

    fun decryptStr(data: String?): String {
        if (data.isNullOrEmpty()) return ""
        val decoded = Base64.decode(data, Base64.DEFAULT)
        return String(initCipher(Cipher.DECRYPT_MODE).doFinal(decoded), Charsets.UTF_8)
    }

    fun encryptHex(data: Any?): String {
        val bytes = toBytes(data) ?: ByteArray(0)
        val encrypted = initCipher(Cipher.ENCRYPT_MODE).doFinal(bytes)
        return encrypted.joinToString("") { "%02x".format(it) }
    }

    fun decryptHex(hex: String?): String {
        if (hex.isNullOrEmpty()) return ""
        val clean = hex.trim()
        val data = ByteArray(clean.length / 2) { i ->
            clean.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return String(initCipher(Cipher.DECRYPT_MODE).doFinal(data), Charsets.UTF_8)
    }
}

class LegadoJsJavaBridge(
    private val appContext: Context,
    private var baseUrl: String,
    initialRaw: Any?,
    private val vars: MutableMap<String, String>,
    private val sourceBridge: LegadoJsSourceBridge,
    private val cookieBridge: LegadoJsCookieBridge,
) {
    private var contentStr: String = when (initialRaw) {
        is String -> initialRaw
        is Map<*, *> -> initialRaw["__html"]?.toString() ?: JSONObject(initialRaw).toString()
        else -> initialRaw?.toString() ?: ""
    }
    private var cachedDoc: Document? = null
    private var cachedJson: Any? = null
    private var jsonParsed = false

    fun put(key: String?, value: Any?): String {
        val valStr = value?.toString() ?: ""
        if (!key.isNullOrEmpty()) vars[key] = valStr
        return valStr
    }

    fun get(key: String?): String = if (key == null) "" else vars[key] ?: ""

    fun setContent(content: Any?, newBaseUrl: String? = null): LegadoJsJavaBridge {
        contentStr = when (content) {
            is Element -> content.outerHtml()
            is Document -> content.outerHtml()
            else -> content?.toString() ?: ""
        }
        if (!newBaseUrl.isNullOrBlank()) baseUrl = newBaseUrl
        cachedDoc = null
        cachedJson = null
        jsonParsed = false
        return this
    }

    // ---------------- Network Helpers ----------------

    fun ajax(url: Any?): String {
        val target = when (url) {
            is NativeArray -> if (url.length > 0) url.get(0, url)?.toString() ?: "" else ""
            is List<*> -> url.firstOrNull()?.toString() ?: ""
            else -> url?.toString() ?: ""
        }
        if (target.isBlank()) return ""
        return runCatching { executeHttp(target, null, null).body() }.getOrDefault("")
    }

    fun ajaxAll(urls: Any?): List<LegadoJsResponse> {
        val list = when (urls) {
            is NativeArray -> (0 until urls.length.toInt()).mapNotNull { urls.get(it, urls)?.toString() }
            is List<*> -> urls.mapNotNull { it?.toString() }
            else -> listOfNotNull(urls?.toString())
        }
        return list.map { u ->
            runCatching { executeHttp(u, null, null) }
                .getOrElse { LegadoJsResponse("", 0, u, emptyMap()) }
        }
    }

    fun connect(url: String?): LegadoJsResponse = connect(url, null)

    fun connect(url: String?, header: String?): LegadoJsResponse {
        val u = url?.trim().orEmpty()
        if (u.isEmpty()) return LegadoJsResponse("", 0, "", emptyMap())
        val extra = if (header.isNullOrBlank()) null else parseOptionHeaders(header)
        return runCatching { executeHttp(u, extra, null) }
            .getOrElse { LegadoJsResponse("", 0, u, emptyMap()) }
    }

    fun get(url: String?, headers: Any? = null): LegadoJsResponse {
        val u = url?.trim().orEmpty()
        if (u.isEmpty()) return LegadoJsResponse("", 0, "", emptyMap())
        return runCatching { executeHttp(u, toHeaderMap(headers), "GET") }
            .getOrElse { LegadoJsResponse("", 0, u, emptyMap()) }
    }

    fun post(url: String?, body: Any?, headers: Any? = null): LegadoJsResponse {
        val u = url?.trim().orEmpty()
        if (u.isEmpty()) return LegadoJsResponse("", 0, "", emptyMap())
        val bodyStr = when (body) {
            null -> ""
            is String -> body
            is Map<*, *> -> JSONObject(body).toString()
            else -> body.toString()
        }
        return runCatching { executeHttp(u, toHeaderMap(headers), "POST", overrideBody = bodyStr) }
            .getOrElse { LegadoJsResponse("", 0, u, emptyMap()) }
    }

    fun head(url: String?, headers: Any? = null): LegadoJsResponse {
        val u = url?.trim().orEmpty()
        if (u.isEmpty()) return LegadoJsResponse("", 0, "", emptyMap())
        return runCatching { executeHttp(u, toHeaderMap(headers), "HEAD") }
            .getOrElse { LegadoJsResponse("", 0, u, emptyMap()) }
    }

    fun webView(html: String?, url: String?, js: String?): String {
        val u = url?.trim().orEmpty()
        if (u.startsWith("http://") || u.startsWith("https://")) {
            return ajax(u)
        }
        return html ?: ""
    }

    fun startBrowser(url: String?, title: String?) {
        // Handled interactively from Flutter UI when needed.
    }

    private fun toHeaderMap(raw: Any?): Map<String, String>? = when (raw) {
        null -> null
        is String -> parseOptionHeaders(raw)
        is Map<*, *> -> raw.entries.mapNotNull { (k, v) ->
            val ks = k?.toString()?.trim().orEmpty()
            if (ks.isNotEmpty() && v != null) ks to v.toString() else null
        }.toMap()
        else -> null
    }

    private fun parseOptionHeaders(raw: String): Map<String, String> {
        val out = linkedMapOf<String, String>()
        val trimmed = raw.trim()
        if (trimmed.startsWith("{")) {
            runCatching {
                val obj = JSONObject(trimmed)
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    if (!obj.isNull(k)) out[k] = obj.optString(k)
                }
                return out
            }
        }
        for (line in trimmed.split('\r', '\n')) {
            val sep = line.indexOf(':')
            if (sep > 0) {
                val k = line.substring(0, sep).trim()
                val v = line.substring(sep + 1).trim()
                if (k.isNotEmpty()) out[k] = v
            }
        }
        return out
    }

    private fun executeHttp(
        rawUrl: String,
        extraHeaders: Map<String, String>?,
        forceMethod: String?,
        overrideBody: String? = null,
    ): LegadoJsResponse {
        var cleanUrl = rawUrl.trim()
        var method = forceMethod ?: "GET"
        var body = overrideBody
        var explicitCharset: String? = null
        val mergedHeaders = linkedMapOf<String, String>()
        mergedHeaders["User-Agent"] =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
        mergedHeaders.putAll(sourceBridge.getHeaderMap())

        // Parse Legado `, {options}` suffix with optional whitespace after comma.
        val splitMatch = Regex(",\\s*\\{").find(cleanUrl)
        if (splitMatch != null) {
            val idx = splitMatch.range.first
            val optText = cleanUrl.substring(idx + 1).trim()
            runCatching {
                val optJson = JSONObject(optText)
                cleanUrl = cleanUrl.substring(0, idx).trim()
                if (forceMethod == null) {
                    method = optJson.optString("method", "GET").uppercase().ifBlank { "GET" }
                }
                if (body == null && !optJson.isNull("body")) {
                    body = optJson.optString("body")
                }
                if (!optJson.isNull("charset")) {
                    explicitCharset = optJson.optString("charset").takeIf { it.isNotBlank() }
                }
                val optHeaders = optJson.optJSONObject("headers")
                if (optHeaders != null) {
                    val keys = optHeaders.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        if (!optHeaders.isNull(k)) mergedHeaders[k] = optHeaders.optString(k)
                    }
                }
            }
        }

        if (!cleanUrl.startsWith("http://", ignoreCase = true) &&
            !cleanUrl.startsWith("https://", ignoreCase = true) &&
            baseUrl.startsWith("http")
        ) {
            cleanUrl = URI(baseUrl).resolve(cleanUrl).toString()
        }
        if (extraHeaders != null) mergedHeaders.putAll(extraHeaders)

        var currentUrl = cleanUrl
        var currentMethod = method
        var currentBody = body

        for (hop in 0..5) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 15000
                readTimeout = 20000
                requestMethod = currentMethod
                setRequestProperty("Accept-Encoding", "gzip, deflate")
                val existingCookie = cookieBridge.getCookie(currentUrl)
                if (existingCookie.isNotEmpty() &&
                    mergedHeaders.keys.none { it.equals("cookie", ignoreCase = true) }
                ) {
                    setRequestProperty("Cookie", existingCookie)
                }
                for ((k, v) in mergedHeaders) {
                    setRequestProperty(k, v)
                }
                if ((currentMethod == "POST" || currentMethod == "PUT") && currentBody != null) {
                    doOutput = true
                    if (mergedHeaders.keys.none { it.equals("content-type", ignoreCase = true) }) {
                        val trimmedBody = currentBody.trimStart()
                        val ct = if (trimmedBody.startsWith("{") || trimmedBody.startsWith("[")) {
                            "application/json; charset=${explicitCharset ?: "UTF-8"}"
                        } else {
                            "application/x-www-form-urlencoded; charset=${explicitCharset ?: "UTF-8"}"
                        }
                        setRequestProperty("Content-Type", ct)
                    }
                    val cs = runCatching { Charset.forName(explicitCharset ?: "UTF-8") }
                        .getOrDefault(Charsets.UTF_8)
                    outputStream.use { it.write(currentBody.toByteArray(cs)) }
                }
            }

            try {
                val status = conn.responseCode
                val respHeaders = linkedMapOf<String, String>()
                conn.headerFields?.forEach { (k, vals) ->
                    if (k != null && vals != null && vals.isNotEmpty()) {
                        respHeaders[k] = vals.joinToString(", ")
                    }
                }
                val setCookies = conn.headerFields?.entries
                    ?.firstOrNull { it.key?.equals("set-cookie", ignoreCase = true) == true }
                    ?.value
                if (!setCookies.isNullOrEmpty()) {
                    val pairs = setCookies.mapNotNull { it.substringBefore(';').trim().takeIf { p -> p.contains('=') } }
                    if (pairs.isNotEmpty()) {
                        cookieBridge.setCookie(currentUrl, pairs.joinToString("; "))
                    }
                }
                if (status in listOf(301, 302, 303, 307, 308)) {
                    val loc = conn.getHeaderField("Location") ?: break
                    currentUrl = URI(currentUrl).resolve(loc).toString()
                    if (status in listOf(301, 302, 303)) {
                        currentMethod = "GET"
                        currentBody = null
                    }
                    continue
                }

                val rawStream = if (status >= 400) (conn.errorStream ?: conn.inputStream) else conn.inputStream
                val encoding = conn.contentEncoding?.lowercase().orEmpty()
                val stream = when {
                    encoding.contains("gzip") -> GZIPInputStream(rawStream)
                    encoding.contains("deflate") -> InflaterInputStream(rawStream)
                    else -> rawStream
                }
                val out = ByteArrayOutputStream()
                stream.use { input ->
                    val buf = ByteArray(16 * 1024)
                    var total = 0
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        total += n
                        if (total > 8 * 1024 * 1024) break
                        out.write(buf, 0, n)
                    }
                }
                val csName = explicitCharset
                    ?: Regex("charset=[\"']?([A-Za-z0-9._-]+)", RegexOption.IGNORE_CASE)
                        .find(conn.contentType ?: "")?.groupValues?.get(1)
                    ?: "auto"
                val decodedText = runCatching {
                    BookTextDecoder.decode(out.toByteArray(), normalizeDecoderCharset(csName))
                }.getOrElse {
                    String(out.toByteArray(), Charsets.UTF_8)
                }
                return LegadoJsResponse(decodedText, status, currentUrl, respHeaders)
            } finally {
                conn.disconnect()
            }
        }
        return LegadoJsResponse("", 0, currentUrl, emptyMap())
    }

    private fun normalizeDecoderCharset(raw: String): String = when (raw.trim().lowercase()) {
        "gbk", "gb2312", "gb18030", "gb_2312-80" -> "GB18030"
        "big5", "big5-hkscs" -> "Big5-HKSCS"
        "utf-8", "utf8" -> "UTF-8"
        "utf-16le", "utf16le" -> "UTF-16LE"
        "utf-16be", "utf16be" -> "UTF-16BE"
        else -> "auto"
    }

    // ---------------- Rule Extraction Helpers ----------------

    fun getString(rule: String?): String = getString(rule, isUrl = false)

    fun getString(rule: String?, isUrl: Boolean): String {
        val list = getStringList(rule, isUrl)
        return if (isUrl) list.firstOrNull() ?: "" else list.joinToString("\n")
    }

    fun getString(rule: String?, mContent: Any?, isUrl: Boolean = false): String {
        if (mContent != null) setContent(mContent)
        return getString(rule, isUrl)
    }

    fun getStringList(rule: String?): List<String> = getStringList(rule, isUrl = false)

    fun getStringList(rule: String?, isUrl: Boolean): List<String> {
        val r = rule?.trim().orEmpty()
        if (r.isEmpty()) return emptyList()
        val rawResults = when {
            r.startsWith("$.") || r.startsWith("$[") || r.startsWith("@json:") -> {
                val path = if (r.startsWith("@json:")) r.substring(6).trim() else r
                evalJsonPathStrings(path)
            }
            r.startsWith("@css:", ignoreCase = true) -> {
                val doc = doc()
                val raw = r.substring(5).trim()
                val at = raw.lastIndexOf('@')
                if (at > 0) {
                    val sel = raw.substring(0, at).trim()
                    val ext = raw.substring(at + 1).trim()
                    extractFromElements(doc.select(sel), ext)
                } else {
                    extractFromElements(doc.select(raw), "text")
                }
            }
            else -> {
                // Handle standard `@` Jsoup chain like `class.item@tag.a.0@href`
                val doc = doc()
                val parts = r.split('@')
                val extractor = if (parts.size > 1 && parts.last().matches(Regex("[a-zA-Z0-9_-]+"))) {
                    parts.last()
                } else "text"
                val chain = if (parts.size > 1 && extractor == parts.last()) parts.dropLast(1) else parts
                var current = Elements(doc)
                for (step in chain) {
                    current = stepJsoup(current, step.trim())
                }
                extractFromElements(current, extractor)
            }
        }
        return rawResults.mapNotNull { item ->
            val v = item.trim()
            if (v.isEmpty()) null
            else if (isUrl && !v.startsWith("http") && baseUrl.startsWith("http")) {
                runCatching { URI(baseUrl).resolve(v).toString() }.getOrDefault(v)
            } else v
        }
    }

    fun getElement(rule: String?): Element? = getElements(rule).firstOrNull()

    fun getElements(rule: String?): Elements {
        val r = rule?.trim().orEmpty()
        if (r.isEmpty()) return Elements()
        val doc = doc()
        if (r.startsWith("@css:", ignoreCase = true)) {
            return doc.select(r.substring(5).trim())
        }
        var current = Elements(doc)
        for (step in r.split('@')) {
            current = stepJsoup(current, step.trim())
        }
        return current
    }

    private fun doc(): Document = cachedDoc ?: Jsoup.parse(contentStr, baseUrl).also { cachedDoc = it }

    private fun stepJsoup(parents: Elements, seg: String): Elements {
        if (seg.isEmpty()) return parents
        var s = seg
        var idx: Int? = null
        val dotNum = Regex("^(.*)\\.(-?\\d+)$").find(s)
        if (dotNum != null && !s.startsWith(".")) {
            s = dotNum.groupValues[1]
            idx = dotNum.groupValues[2].toIntOrNull()
        }
        val out = Elements()
        for (p in parents) {
            val matched = when {
                s == "children" -> p.children()
                s.startsWith("class.") -> p.getElementsByClass(s.substring(6).trim())
                s.startsWith("id.") -> p.getElementById(s.substring(3).trim())?.let { Elements(it) } ?: Elements()
                s.startsWith("tag.") -> p.getElementsByTag(s.substring(4).trim())
                s.startsWith("text.") -> p.getElementsContainingText(s.substring(5).trim())
                else -> p.select(s)
            }
            if (idx != null) {
                val actual = if (idx < 0) matched.size + idx else idx
                if (actual in matched.indices) out.add(matched[actual])
            } else {
                out.addAll(matched)
            }
        }
        return out
    }

    private fun extractFromElements(elements: Elements, ext: String): List<String> = elements.mapNotNull { el ->
        when (ext.lowercase()) {
            "text" -> el.text()
            "textnodes" -> el.textNodes().mapNotNull { it.text().trim().takeIf { t -> t.isNotEmpty() } }.joinToString("\n")
            "owntext" -> el.ownText()
            "html" -> el.html()
            "all", "outerhtml" -> el.outerHtml()
            else -> el.attr(ext).takeIf { it.isNotEmpty() }
        }
    }

    private fun evalJsonPathStrings(path: String): List<String> {
        if (!jsonParsed) {
            jsonParsed = true
            val t = contentStr.trim()
            cachedJson = when {
                t.startsWith("{") -> runCatching { JSONObject(t) }.getOrNull()
                t.startsWith("[") -> runCatching { JSONArray(t) }.getOrNull()
                else -> null
            }
        }
        val root = cachedJson ?: return emptyList()
        var current = listOf<Any?>(root)
        var expr = path.removePrefix("$")
        while (expr.isNotEmpty()) {
            if (expr.startsWith(".")) {
                expr = expr.substring(1)
                val end = expr.indexOfAny(charArrayOf('.', '[')).let { if (it < 0) expr.length else it }
                val field = expr.substring(0, end)
                expr = expr.substring(end)
                current = current.flatMap { node ->
                    when {
                        field == "*" && node is JSONArray -> (0 until node.length()).map { node.opt(it) }
                        node is JSONObject && !node.isNull(field) -> listOf(node.opt(field))
                        else -> emptyList()
                    }
                }
            } else if (expr.startsWith("[")) {
                val close = expr.indexOf(']')
                if (close < 0) break
                val inside = expr.substring(1, close).trim()
                expr = expr.substring(close + 1)
                current = current.flatMap { node ->
                    when {
                        inside == "*" && node is JSONArray -> (0 until node.length()).map { node.opt(it) }
                        inside.toIntOrNull() != null && node is JSONArray -> {
                            var idx = inside.toInt()
                            if (idx < 0) idx += node.length()
                            if (idx in 0 until node.length()) listOf(node.opt(idx)) else emptyList()
                        }
                        node is JSONObject -> {
                            val keyName = inside.trim('\'', '"')
                            if (!node.isNull(keyName)) listOf(node.opt(keyName)) else emptyList()
                        }
                        else -> emptyList()
                    }
                }
            } else {
                break
            }
        }
        return current.mapNotNull { it?.toString() }
    }

    // ---------------- Encoding / Crypto / Utility APIs ----------------

    fun encodeURI(str: String?): String = encodeURI(str, "UTF-8")
    fun encodeURI(str: String?, enc: String?): String {
        val s = str ?: return ""
        return runCatching {
            URLEncoder.encode(s, enc?.takeIf { it.isNotBlank() } ?: "UTF-8").replace("+", "%20")
        }.getOrDefault(s)
    }

    fun base64Encode(str: String?): String = base64Encode(str, Base64.NO_WRAP)
    fun base64Encode(str: String?, flags: Int): String =
        Base64.encodeToString((str ?: "").toByteArray(Charsets.UTF_8), flags)

    fun base64Decode(str: String?): String = base64Decode(str, "UTF-8")
    fun base64Decode(str: String?, charset: String?): String {
        if (str.isNullOrEmpty()) return ""
        val cs = runCatching { Charset.forName(charset ?: "UTF-8") }.getOrDefault(Charsets.UTF_8)
        return String(Base64.decode(str, Base64.DEFAULT), cs)
    }

    fun base64DecodeToByteArray(str: String?): ByteArray =
        if (str.isNullOrEmpty()) ByteArray(0) else Base64.decode(str, Base64.DEFAULT)

    fun hexDecodeToString(hex: String?): String {
        if (hex.isNullOrEmpty()) return ""
        val clean = hex.trim()
        val bytes = ByteArray(clean.length / 2) { i ->
            clean.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return String(bytes, Charsets.UTF_8)
    }

    fun hexEncodeToString(utf8: String?): String =
        (utf8 ?: "").toByteArray(Charsets.UTF_8).joinToString("") { "%02x".format(it) }

    fun md5Encode(str: String?): String = digest("MD5", str ?: "")
    fun md5Encode16(str: String?): String {
        val full = md5Encode(str)
        return if (full.length >= 24) full.substring(8, 24) else full
    }
    fun sha256Encode(str: String?): String = digest("SHA-256", str ?: "")

    private fun digest(algo: String, input: String): String {
        val bytes = MessageDigest.getInstance(algo).digest(input.toByteArray(Charsets.UTF_8))
        return bytes.joinToString("") { "%02x".format(it) }
    }

    fun timeFormat(time: Long): String =
        SimpleDateFormat("yyyy/MM/dd HH:mm", Locale.getDefault()).format(Date(time))

    fun timeFormatUTC(time: Long, format: String?, sh: Int): String {
        val sdf = SimpleDateFormat(format?.ifBlank { "yyyy-MM-dd HH:mm:ss" } ?: "yyyy-MM-dd HH:mm:ss", Locale.ROOT)
        sdf.timeZone = TimeZone.getTimeZone("GMT${if (sh >= 0) "+$sh" else "$sh"}")
        return sdf.format(Date(time))
    }

    fun t2s(text: String?): String = text ?: ""
    fun s2t(text: String?): String = text ?: ""

    fun htmlFormat(str: String?): String =
        if (str.isNullOrEmpty()) "" else Jsoup.parse(str).text()

    fun randomUUID(): String = UUID.randomUUID().toString()

    fun androidId(): String = runCatching {
        Settings.Secure.getString(appContext.contentResolver, Settings.Secure.ANDROID_ID)
    }.getOrNull() ?: "android"

    fun log(msg: Any?): Any? = msg

    fun toast(msg: Any?) {
        val text = msg?.toString() ?: return
        Handler(Looper.getMainLooper()).post {
            Toast.makeText(appContext, text, Toast.LENGTH_SHORT).show()
        }
    }

    fun longToast(msg: Any?) {
        val text = msg?.toString() ?: return
        Handler(Looper.getMainLooper()).post {
            Toast.makeText(appContext, text, Toast.LENGTH_LONG).show()
        }
    }

    fun createSymmetricCrypto(transformation: String, key: Any?, iv: Any? = null): LegadoJsSymmetricCrypto =
        LegadoJsSymmetricCrypto(transformation, key, iv)
}
