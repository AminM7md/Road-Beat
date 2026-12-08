import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.math.abs

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.road_beat"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    packaging {
        jniLibs {
            // Extract native .so libraries cleanly on Rockchip rk3326s / OEM car kernels.
            useLegacyPackaging = true
        }
    }

    defaultConfig {
        applicationId = "com.example.road_beat"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

val flutterExpectedOutputsDir: File = rootProject.projectDir.parentFile.resolve("build/app/outputs")

fun overwriteFileWithRetry(srcFile: File, dstFile: File) {
    dstFile.parentFile?.mkdirs()

    dstFile.parentFile?.listFiles { _, name ->
        name.startsWith("${dstFile.name}.stale-")
    }?.forEach { stale ->
        runCatching { Files.deleteIfExists(stale.toPath()) }
    }

    var lastException: IOException? = null
    for (attempt in 1..20) {
        try {
            if (dstFile.exists() && !dstFile.canWrite()) {
                dstFile.setWritable(true)
            }

            if (dstFile.exists()) {
                val staleFile = dstFile.resolveSibling("${dstFile.name}.stale-${System.nanoTime()}")
                val movedExisting = runCatching {
                    Files.move(
                        dstFile.toPath(),
                        staleFile.toPath(),
                        StandardCopyOption.REPLACE_EXISTING,
                    )
                }.isSuccess

                if (movedExisting) {
                    try {
                        Files.copy(
                            srcFile.toPath(),
                            dstFile.toPath(),
                            StandardCopyOption.REPLACE_EXISTING,
                        )
                        runCatching { Files.deleteIfExists(staleFile.toPath()) }
                        dstFile.setLastModified(srcFile.lastModified())
                        return
                    } catch (copyEx: IOException) {
                        if (!dstFile.exists() && staleFile.exists()) {
                            runCatching { Files.move(staleFile.toPath(), dstFile.toPath()) }
                        }
                        throw copyEx
                    }
                }
            }

            try {
                Files.copy(
                    srcFile.toPath(),
                    dstFile.toPath(),
                    StandardCopyOption.REPLACE_EXISTING,
                )
            } catch (_: IOException) {
                srcFile.inputStream().use { input ->
                    FileOutputStream(dstFile, false).use { output ->
                        input.copyTo(output, bufferSize = 256 * 1024)
                    }
                }
            }

            dstFile.setLastModified(srcFile.lastModified())
            return
        } catch (e: IOException) {
            lastException = e
            if (attempt < 20) {
                Thread.sleep(250)
            }
        }
    }

    throw IOException(
        "Failed to copy ${srcFile.absolutePath} to ${dstFile.absolutePath} after multiple retries. " +
            "Ensure no other process (such as adb or an active debug session) is locking the APK.",
        lastException,
    )
}

tasks.matching { task ->
    val isAssembleVariant =
        task.name.startsWith("assemble") &&
            task.name != "assemble" &&
            !task.name.endsWith("Test")
    val isBundleVariant =
        task.name.startsWith("bundle") &&
            task.name != "bundle" &&
            !task.name.endsWith("Test")
    isAssembleVariant || isBundleVariant
}.configureEach {
    val outputsDirProvider = layout.buildDirectory.dir("outputs")
    val expectedOutputsDir = flutterExpectedOutputsDir
    doLast {
        synchronized(expectedOutputsDir.canonicalPath.intern()) {
            val generatedOutputs = outputsDirProvider.get().asFile
            if (!generatedOutputs.exists()) return@synchronized

            val now = System.currentTimeMillis()
            generatedOutputs.walkTopDown().forEach { src ->
                if (src.name.contains(".stale-")) return@forEach
                val relPath = src.toRelativeString(generatedOutputs)
                val dst =
                    if (relPath.isEmpty()) {
                        expectedOutputsDir
                    } else {
                        expectedOutputsDir.resolve(relPath)
                    }

                if (src.isDirectory) {
                    dst.mkdirs()
                } else if (src.isFile) {
                    val recentlyBuilt = now - src.lastModified() < 60_000L
                    val upToDate =
                        !recentlyBuilt &&
                            dst.exists() &&
                            dst.length() == src.length() &&
                            abs(dst.lastModified() - src.lastModified()) <= 2_000L
                    if (!upToDate) {
                        overwriteFileWithRetry(src, dst)
                    }
                }
            }
        }
    }
}
