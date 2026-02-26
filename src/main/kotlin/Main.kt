package cz.schrek

import java.io.IOException
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.time.LocalDate
import java.time.format.DateTimeFormatter

private const val GOOGLE_HOME = "https://www.google.com/?hl=en"
private const val GOOGLE_BASE = "https://www.google.com"
private val DATE_FORMAT: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE

fun main(args: Array<String>) {
    try {
        val outputDir = resolveOutputDir(args)
        val today = LocalDate.now()
        val targetFile = outputDir.resolve("google_doodle_${DATE_FORMAT.format(today)}.gif")

        if (Files.exists(targetFile)) {
            println("Already exists: $targetFile")
            return
        }

        Files.createDirectories(outputDir)

        val client = HttpClient.newBuilder()
            .followRedirects(HttpClient.Redirect.NORMAL)
            .build()

        val homepageHtml = fetchText(client, GOOGLE_HOME)
        val doodleUrl = extractDoodleUrl(homepageHtml)
            ?: error("Failed to find a doodle URL on the Google homepage.")

        val imageResponse = fetchBytes(client, doodleUrl)
        val contentType = imageResponse.headers().firstValue("Content-Type").orElse("").lowercase()
        val sourceExtension = guessExtension(doodleUrl, contentType)
        val tempSource = Files.createTempFile("google_doodle_source_", sourceExtension)

        try {
            Files.write(tempSource, imageResponse.body())
            if (isGif(contentType, sourceExtension)) {
                Files.move(tempSource, targetFile, StandardCopyOption.REPLACE_EXISTING)
                println("Saved GIF: $targetFile")
                return
            }

            val tempGif = Files.createTempFile("google_doodle_", ".gif")
            try {
                convertToGif(tempSource, tempGif)
                Files.move(tempGif, targetFile, StandardCopyOption.REPLACE_EXISTING)
                println("Converted and saved GIF: $targetFile")
            } finally {
                Files.deleteIfExists(tempGif)
            }
        } finally {
            Files.deleteIfExists(tempSource)
        }
    } catch (e: Exception) {
        System.err.println("ERROR: ${e.message}")
        e.printStackTrace(System.err)
        kotlin.system.exitProcess(1)
    }
}

private fun resolveOutputDir(args: Array<String>): Path {
    if (args.isEmpty()) {
        return Path.of(".")
    }
    if (args.size == 1) {
        return Path.of(args[0])
    }
    if (args.size == 2 && args[0] == "--out") {
        return Path.of(args[1])
    }
    error("Usage: <program> [outputDir] or <program> --out <outputDir>")
}

private fun fetchText(client: HttpClient, url: String): String {
    val request = HttpRequest.newBuilder()
        .uri(URI.create(url))
        .header("User-Agent", "Mozilla/5.0 (compatible; DoodleFetcher/1.0)")
        .GET()
        .build()
    val response = client.send(request, HttpResponse.BodyHandlers.ofString())
    if (response.statusCode() != 200) {
        throw IOException("HTTP ${response.statusCode()} while fetching homepage.")
    }
    return response.body()
}

private fun fetchBytes(client: HttpClient, url: String): HttpResponse<ByteArray> {
    val request = HttpRequest.newBuilder()
        .uri(URI.create(url))
        .header("User-Agent", "Mozilla/5.0 (compatible; DoodleFetcher/1.0)")
        .GET()
        .build()
    val response = client.send(request, HttpResponse.BodyHandlers.ofByteArray())
    if (response.statusCode() != 200) {
        throw IOException("HTTP ${response.statusCode()} while downloading doodle.")
    }
    return response
}

private fun extractDoodleUrl(html: String): String? {
    val regex = Regex("""(?i)(https?://www\.google\.com|//www\.google\.com)?(/logos/doodles/[^"'\\s>]+)""")
    val match = regex.find(html) ?: return null
    val urlPart = match.groupValues[1]
    val pathPart = match.groupValues[2]
    val rawUrl = if (urlPart.isNotBlank()) {
        if (urlPart.startsWith("//")) {
            "https:$urlPart$pathPart"
        } else {
            "$urlPart$pathPart"
        }
    } else {
        "$GOOGLE_BASE$pathPart"
    }
    return rawUrl.replace("&amp;", "&")
}

private fun guessExtension(url: String, contentType: String): String {
    val normalizedUrl = url.substringBefore("?")
    val dotIndex = normalizedUrl.lastIndexOf('.')
    if (dotIndex != -1 && dotIndex < normalizedUrl.length - 1) {
        val ext = normalizedUrl.substring(dotIndex).lowercase()
        if (ext.length <= 5) {
            return ext
        }
    }
    return when {
        contentType.contains("gif") -> ".gif"
        contentType.contains("png") -> ".png"
        contentType.contains("webp") -> ".webp"
        contentType.contains("jpeg") -> ".jpg"
        else -> ".img"
    }
}

private fun isGif(contentType: String, extension: String): Boolean {
    return contentType.contains("gif") || extension == ".gif"
}

private fun convertToGif(source: Path, target: Path) {
    val candidates = listOf("magick", "convert")
    var lastError: String? = null

    for (cmd in candidates) {
        val process = ProcessBuilder(cmd, source.toString(), target.toString())
            .redirectErrorStream(true)
            .start()
        val output = process.inputStream.bufferedReader().readText()
        val exit = process.waitFor()
        if (exit == 0 && Files.exists(target)) {
            return
        }
        lastError = "Command '$cmd' failed (exit $exit). Output: ${output.trim()}"
    }

    error(
        "Conversion to GIF failed. Ensure ImageMagick is installed and on PATH. " +
            (lastError ?: "No conversion tool found.")
    )
}
