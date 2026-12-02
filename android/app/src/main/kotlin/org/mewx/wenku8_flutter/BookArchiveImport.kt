package org.mewx.wenku8_flutter

import android.app.Activity
import java.io.File

/** Minimal compatibility stubs for optional PDF/markup/archive import helpers omitted from the upstream public source export. */
internal class BookPdfImport(private val activity: Activity, private val staging: File) {
    fun read(name: String, input: BookDocumentInput, writer: BookEpubWriter) {
        throw IllegalStateException("当前源码构建暂不支持 PDF 导入转换")
    }
}

internal class BookMarkupImport(
    private val staging: File,
    private val pdfReader: (String, BookDocumentInput, BookEpubWriter) -> Unit,
)

internal class BookArchiveImport(private val staging: File) {
    var documents: BookMarkupImport? = null

    companion object {
        const val MAX_ARCHIVE: Long = 512L * 1024 * 1024
        private val supportedExtensions = setOf(
            "txt", "epub", "mobi", "azw", "azw3", "fb2", "pdf",
            "rtf", "doc", "docx", "html", "htm", "xhtml", "md", "markdown", "zip",
        )

        fun supported(name: String): Boolean {
            val dot = name.lastIndexOf('.')
            if (dot < 0 || dot == name.length - 1) return false
            return name.substring(dot + 1).lowercase() in supportedExtensions
        }

        fun limit(name: String): Long =
            if (name.endsWith(".txt", ignoreCase = true)) BookTextDecoder.MAX_TEXT else MAX_ARCHIVE
    }

    fun prepare(name: String, source: File): List<Map<String, Any?>> {
        val ext = name.substringAfterLast('.', "").lowercase()
        return if (ext == "txt" || ext == "epub") {
            listOf(mapOf("name" to name, "path" to source.path, "error" to null))
        } else {
            listOf(mapOf("name" to name, "path" to null, "error" to "当前源码构建仅支持直接导入 TXT/EPUB 或使用自定义书源"))
        }
    }

    fun prepare(name: String, input: BookDocumentInput): List<Map<String, Any?>> {
        input.file?.let { return prepare(name, it) }
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext != "txt" && ext != "epub") {
            return listOf(mapOf("name" to name, "path" to null, "error" to "当前源码构建仅支持直接导入 TXT/EPUB 或使用自定义书源"))
        }
        staging.mkdirs()
        val max = limit(name)
        val target = File.createTempFile("import-", ".source", staging)
        try {
            input.inputStream().use { stream ->
                target.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var size = 0L
                    while (true) {
                        val count = stream.read(buffer)
                        if (count < 0) break
                        size += count
                        require(size <= max) { "文件超过 ${max / (1024 * 1024)} MiB 大小限制" }
                        output.write(buffer, 0, count)
                    }
                    output.fd.sync()
                }
            }
            return listOf(mapOf("name" to name, "path" to target.path, "error" to null))
        } catch (error: Exception) {
            target.delete()
            throw error
        }
    }
}
