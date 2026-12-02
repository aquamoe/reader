package org.mewx.wenku8_flutter

import android.app.Activity
import android.net.Uri
import java.io.File

/** Compatibility stub for folder scanning omitted from the upstream public source export. */
internal class BookFolderScanner(private val activity: Activity) {
    fun canReadAll(): Boolean = false

    fun selectAll(): Map<String, Any>? = null

    fun select(uri: Uri, flags: Int): Map<String, Any>? = null

    fun info(): Map<String, Any>? = null

    fun setAutomatic(value: Boolean) = Unit

    fun disconnect() = Unit

    fun scan(): Map<String, Any> = mapOf(
        "books" to emptyList<Any>(),
        "total" to 0,
        "unchanged" to 0,
        "warnings" to emptyList<String>(),
    )

    fun formats(): Set<String> = emptySet()

    fun setFormats(extensions: List<String>) = Unit

    fun stage(token: String, root: File, copy: (Uri, File, Long) -> Unit): Map<String, Any> =
        throw IllegalStateException("当前源码构建未启用目录扫描导入")

    fun link(token: String, links: BookTextLinks, root: File, copy: (Uri, File, Long) -> Unit): Map<String, Any> =
        throw IllegalStateException("当前源码构建未启用目录扫描关联")

    fun markImported(token: String) = Unit

    fun finish() = Unit
}
