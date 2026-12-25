import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.chaquo.python")
}

// Release signing key, kept out of the repo. CI writes key.properties from
// repository secrets; locally it is absent and release falls back to the
// debug key. Every release APK uses the one shared key so updates install
// over each other instead of forcing an uninstall.
// Machine-local overrides (android/local.properties, untracked). Here:
// `chaquopy.buildPython`, because Chaquopy otherwise looks for python3.15 on
// PATH and kuhy's flutter wrapper strips ~/.local/bin, where uv links it.
val localProperties = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

// Short sha of the commit being built, baked into the APK as an asset
// (tunedeck_git_sha.txt) for the diagnostics report; "unknown" outside a
// checkout. Not a resValue: merged resources are an R8 input, so a per-commit
// resource made every commit, even a Dart-only one, rerun R8 (~28 s).
val gitSha: String = runCatching {
    providers.exec {
        commandLine("git", "rev-parse", "--short", "HEAD")
        isIgnoreExitValue = true
    }.standardOutput.asText.get().trim()
}.getOrDefault("").ifEmpty { "unknown" }

android {
    namespace = "com.kuhy.tunedeck"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        if (keystoreProperties.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    defaultConfig {
        applicationId = "com.kuhy.tunedeck"
        // webview_flutter_android needs 24; audio_service and Chaquopy less.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // CI overrides both with the commit count / pubspec version.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // The emulator (x86_64) and the Pixel (arm64-v8a). Chaquopy and the
        // bundled QuickJS binary both exist only for these two.
        // Replace, not append: the Flutter plugin pre-fills armeabi-v7a, for
        // which Chaquopy has no Python 3.15.
        ndk {
            abiFilters.clear()
            abiFilters.addAll(listOf("x86_64", "arm64-v8a"))
        }
    }

    packaging {
        jniLibs {
            // libqjs.so is an executable (QuickJS-NG, built and stripped by
            // scripts/build_qjs_android.sh), not a library: it has to be
            // extracted to nativeLibraryDir, the one app path Android still
            // lets an app exec from.
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            // Keeps what only Python calls (see the file).
            proguardFiles("proguard-rules.pro")
            // Resource shrinking off: with it on, R8 reruns (~25 s) on every
            // versionCode bump. Costs APK size only; code shrinking stays.
            isShrinkResources = false
            // CI's apksigner step fails the build if this falls back to debug.
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
        }
    }
}

// core/requirements.txt is the one list of the core's runtime pins (desktop
// installs it as-is). Android takes all of it except brotli: no Android wheel
// exists for Python 3.15 (PyPI 1.2.0 ships none, Chaquopy's index stops at
// cp313) and Chaquopy 17 installs binaries only; yt-dlp treats it as optional.
// yt-dlp itself is in no manifest: the core downloads the master zipapp.
val coreRequirements: List<String> =
    rootProject.file("../core/requirements.txt").readLines()
        .map { it.substringBefore("#").trim() }
        .filter { it.isNotEmpty() && !it.lowercase().startsWith("brotli") }

chaquopy {
    defaultConfig {
        // Newest Python Chaquopy 17.1 supports; buildPython must match it.
        version = "3.15"
        localProperties.getProperty("chaquopy.buildPython")?.let { buildPython(it) }
        pip {
            coreRequirements.forEach { install(it) }
        }
    }
    sourceSets {
        getByName("main") {
            // The shared core is bundled from its one source tree, never
            // copied: only the package itself, none of core/'s venv, caches,
            // tests or egg-info.
            srcDir("../../core")
            include("tunedeck_host.py", "tunedeck_core/**/*.py")
        }
        // Debug only: the self-test fault switches (tunedeck_selftest.py).
        getByName("debug") {
            srcDir("src/debug/python")
        }
    }
}

/** Writes [sha] to tunedeck_git_sha.txt in a generated assets dir. */
abstract class GitShaAsset : DefaultTask() {
    @get:Input
    abstract val sha: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun write() {
        outputDir.get().file("tunedeck_git_sha.txt").asFile.writeText(sha.get())
    }
}

val gitShaAsset = tasks.register<GitShaAsset>("tunedeckGitShaAsset") {
    sha.set(gitSha)
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(gitShaAsset, GitShaAsset::outputDir)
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

// The Dart code compiles beside Kotlin, dex and packaging: see flutter_worker.gradle.
apply(from = rootProject.file("flutter_worker.gradle"))
