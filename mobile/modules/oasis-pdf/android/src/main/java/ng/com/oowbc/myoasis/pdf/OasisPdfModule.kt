package ng.com.oowbc.myoasis.pdf

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import kotlin.math.roundToInt

/**
 * Render one page at a time using Android's platform PDF renderer.
 * Only app-owned local PDF files are accepted; no URLs or script execution.
 */
class OasisPdfModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("OasisPdf")
    AsyncFunction("renderPage") { uri: String, requested: Int, requestedWidth: Int ->
      val context = appContext.reactContext ?: throw IllegalStateException("Reader context unavailable")
      val parsed = Uri.parse(uri)
      require(parsed.scheme == "file") { "Only local PDF files may be opened." }
      val source = File(requireNotNull(parsed.path)).canonicalFile
      val safeRoots = listOf(context.filesDir, context.cacheDir).map { it.canonicalFile }
      require(safeRoots.any { source.path.startsWith(it.path + File.separator) }) { "Invalid PDF file location." }
      require(source.isFile && source.length() in 5L..(20L * 1024 * 1024)) { "PDF file unavailable or too large." }

      val descriptor = ParcelFileDescriptor.open(source, ParcelFileDescriptor.MODE_READ_ONLY)
      val renderer = try { PdfRenderer(descriptor) } catch (e: Exception) {
        descriptor.close()
        throw e
      }
      renderer.use { pdf ->
        val count = pdf.pageCount
        require(count > 0) { "The PDF has no readable pages." }
        val pageNumber = requested.coerceIn(1, count)
        pdf.openPage(pageNumber - 1).use { page ->
          val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
          val constrained = manager?.isLowRamDevice == true || (manager?.memoryClass ?: 256) <= 128
          val maxWidth = if (constrained) 1200 else 2000
          val maxHeight = if (constrained) 2000.0 else 3400.0
          val scale = minOf(requestedWidth.coerceIn(300, maxWidth).toDouble() / page.width,
            maxHeight / page.height)
          val width = (page.width * scale).roundToInt().coerceAtLeast(1)
          val height = (page.height * scale).roundToInt().coerceAtLeast(1)
          val dir = File(context.cacheDir, "oasis-pdf-renders")
          if (!dir.exists()) dir.mkdirs()
          val identifier = MessageDigest.getInstance("SHA-256")
            .digest("${source.path}:${source.length()}:${source.lastModified()}:${pageNumber}:${width}:${height}".toByteArray())
            .joinToString("") { "%02x".format(it) }
          val output = File(dir, "$identifier.jpg")
          if (!output.isFile || output.length() < 64) {
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val temp = File.createTempFile("page-", ".tmp", dir)
            try {
              bitmap.eraseColor(Color.WHITE)
              page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
              FileOutputStream(temp).use { stream ->
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 93, stream)) { "The page could not be saved." }
              }
              if (!temp.renameTo(output)) {
                temp.copyTo(output, overwrite = true)
              }
            } finally {
              bitmap.recycle()
              temp.delete()
            }
          }
          output.setLastModified(System.currentTimeMillis())
          // Bound the render cache; never remove the page currently being returned.
          val others = dir.listFiles()?.filter { it.isFile && it != output }?.sortedByDescending { it.lastModified() } ?: emptyList()
          others.drop(35).forEach { it.delete() }
          mapOf(
            "uri" to Uri.fromFile(output).toString(),
            "page" to pageNumber,
            "total" to count,
            "width" to width,
            "height" to height
          )
        }
      }
    }
  }
}
