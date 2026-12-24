package io.github.rajasjoshi.worthly

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The folder for automatic backups (lib/src/backup_folders.dart), on
 * [CHANNEL]. "pick" opens Android's folder picker and keeps permission to
 * use the folder after restarts; it answers the folder's link ("uri") and
 * "name", or null when cancelled. "write", "read", "list" and "delete"
 * work on files directly in that folder, by name. "release" gives the
 * permission back. A folder that can't be used any more, because it was
 * deleted or its permission was taken back, fails with the code "gone".
 *
 * Apps may not write to other apps' folders with plain file paths, so
 * this goes through Android's document calls. Files are read and written
 * off the main thread.
 */
class BackupFolders(private val activity: Activity, private val channel: MethodChannel) {
    companion object {
        const val CHANNEL = "io.github.rajasjoshi.worthly/backups"
        const val PICK_REQUEST = 4127
        private const val READ_WRITE =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }

    private val io: ExecutorService = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            val tree = (args?.get("uri") as? String)?.let(Uri::parse)
            val name = args?.get("name") as? String
            when (call.method) {
                "pick" -> pick(result)
                "write" -> {
                    val bytes = args?.get("bytes") as? ByteArray
                    if (tree == null || name == null || bytes == null) {
                        missing(result)
                    } else {
                        work(result) {
                            write(tree, name, bytes)
                            null
                        }
                    }
                }
                "read" ->
                    if (tree == null || name == null) missing(result) else work(result) { read(tree, name) }
                "list" ->
                    if (tree == null) missing(result) else work(result) { files(tree).keys.toList() }
                "delete" ->
                    if (tree == null || name == null) {
                        missing(result)
                    } else {
                        work(result) {
                            delete(tree, name)
                            null
                        }
                    }
                "release" -> {
                    if (tree != null) release(tree)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        pending?.success(null)
        pending = null
        io.shutdown()
    }

    private fun missing(result: MethodChannel.Result) =
        result.error("failed", "Worthly asked for a backup file without its folder or name.", null)

    private fun pick(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("failed", "The folder picker is already open.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
            READ_WRITE or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
        )
        pending = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, PICK_REQUEST)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("failed", "This device has no folder picker.", null)
        }
    }

    /** The picker's answer. True when it was for this class. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_REQUEST) return false
        val result = pending ?: return true
        pending = null
        val tree = data?.data
        if (resultCode != Activity.RESULT_OK || tree == null) {
            result.success(null)
            return true
        }
        try {
            activity.contentResolver.takePersistableUriPermission(tree, READ_WRITE)
        } catch (e: SecurityException) {
            result.error(
                "failed",
                "Worthly couldn't keep access to that folder. Try another one.",
                null,
            )
            return true
        }
        work(result) {
            val name = try {
                displayName(tree)
            } catch (e: Exception) {
                null
            }
            mapOf("uri" to tree.toString(), "name" to (name ?: "Backups"))
        }
        return true
    }

    private fun work(result: MethodChannel.Result, job: () -> Any?) {
        try {
            io.execute {
                try {
                    val value = job()
                    main.post { result.success(value) }
                } catch (e: SecurityException) {
                    main.post { gone(result) }
                } catch (e: FileNotFoundException) {
                    main.post { gone(result) }
                } catch (e: IllegalArgumentException) {
                    // A link Android no longer knows.
                    main.post { gone(result) }
                } catch (e: Exception) {
                    main.post {
                        result.error(
                            "failed",
                            "The backup folder couldn't be used. Check that there is space.",
                            null,
                        )
                    }
                }
            }
        } catch (e: Exception) {
            result.error("failed", "The backup folder couldn't be used.", null)
        }
    }

    private fun gone(result: MethodChannel.Result) =
        result.error("gone", "Worthly can't open the backup folder any more.", null)

    private fun folderDoc(tree: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

    private fun displayName(tree: Uri): String? =
        activity.contentResolver.query(
            folderDoc(tree),
            arrayOf(Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { if (it.moveToFirst()) it.getString(0) else null }

    /** The files directly in the folder, by name. */
    private fun files(tree: Uri): Map<String, Uri> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )
        val cursor = activity.contentResolver.query(
            children,
            arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE),
            null,
            null,
            null,
        ) ?: throw FileNotFoundException("The folder can't be listed.")
        val out = HashMap<String, Uri>()
        cursor.use {
            while (it.moveToNext()) {
                val id = it.getString(0) ?: continue
                val name = it.getString(1) ?: continue
                if (it.getString(2) == Document.MIME_TYPE_DIR) continue
                out[name] = DocumentsContract.buildDocumentUriUsingTree(tree, id)
            }
        }
        return out
    }

    private fun write(tree: Uri, name: String, bytes: ByteArray) {
        val resolver = activity.contentResolver
        val doc = files(tree)[name]
            ?: DocumentsContract.createDocument(resolver, folderDoc(tree), "application/json", name)
            ?: throw IOException("The file couldn't be made.")
        // "wt" empties the file first; a few providers know only "w".
        val out = try {
            resolver.openOutputStream(doc, "wt")
        } catch (e: IllegalArgumentException) {
            resolver.openOutputStream(doc, "w")
        } ?: throw IOException("The file couldn't be opened.")
        out.use { it.write(bytes) }
    }

    private fun read(tree: Uri, name: String): ByteArray? {
        val doc = files(tree)[name] ?: return null
        return activity.contentResolver.openInputStream(doc)?.use { it.readBytes() }
    }

    private fun delete(tree: Uri, name: String) {
        val doc = files(tree)[name] ?: return
        DocumentsContract.deleteDocument(activity.contentResolver, doc)
    }

    private fun release(tree: Uri) {
        try {
            activity.contentResolver.releasePersistableUriPermission(tree, READ_WRITE)
        } catch (e: SecurityException) {
            // Already given back.
        }
    }
}
