package ng.com.oowbc.myoasis.pdf

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.io.File
import java.security.MessageDigest

class OasisUpdateFileProvider : FileProvider()

@Suppress("DEPRECATION")
class OasisUpdateModule : Module() {
  private fun hex(bytes: ByteArray) = bytes.joinToString("") { "%02x".format(it) }
  private fun signer(info: PackageInfo): String {
    val signatures = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures
    require(signatures?.size == 1) { "Cannot verify the APK signer." }
    return hex(MessageDigest.getInstance("SHA-256").digest(signatures!![0].toByteArray()))
  }
  private fun version(info: PackageInfo) = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
  private fun flags() = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
  override fun definition() = ModuleDefinition {
    Name("OasisUpdate")
    AsyncFunction("information") {
      val context = appContext.reactContext ?: throw IllegalStateException("Application unavailable.")
      val info = context.packageManager.getPackageInfo(context.packageName, flags())
      mapOf("versionCode" to version(info).toDouble(), "version" to (info.versionName ?: ""), "signerSha256" to signer(info))
    }
    AsyncFunction("install") { url: String, expectedHash: String, expectedVersion: Int ->
      val context = appContext.reactContext ?: throw IllegalStateException("Application unavailable.")
      val uri = Uri.parse(url)
      require(uri.scheme == "file") { "Invalid local update path." }
      val file = File(requireNotNull(uri.path)).canonicalFile
      val directory = File(context.cacheDir,"oasis-updates").canonicalFile
      require(file.path.startsWith(directory.path+File.separator) && file.isFile && file.length() in 1L..(100L*1024*1024)) { "Invalid update file." }
      val digest = MessageDigest.getInstance("SHA-256")
      file.inputStream().use { input -> val buffer=ByteArray(65536);while(true){val n=input.read(buffer);if(n<0)break;digest.update(buffer,0,n)} }
      require(hex(digest.digest()).equals(expectedHash,true)) { "Update integrity check failed." }
      val pm=context.packageManager
      val installed=pm.getPackageInfo(context.packageName,flags())
      val incoming=pm.getPackageArchiveInfo(file.absolutePath,flags()) ?: throw IllegalArgumentException("Invalid Android package.")
      require(incoming.packageName==context.packageName && signer(incoming)==signer(installed)) { "The update is not signed by this app's signing key." }
      require(version(incoming)==expectedVersion.toLong() && version(incoming)>version(installed)) { "The update version is not valid." }
      if(Build.VERSION.SDK_INT>=26 && !pm.canRequestPackageInstalls()){
        context.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:"+context.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        return@AsyncFunction "permission"
      }
      val content=FileProvider.getUriForFile(context,context.packageName+".oasisupdates",file)
      val intent=Intent(Intent.ACTION_VIEW).setDataAndType(content,"application/vnd.android.package-archive")
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
      context.startActivity(intent)
      "installer"
    }
  }
}
