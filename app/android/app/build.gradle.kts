import java.util.Base64
import java.util.Properties
import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.TaskAction

abstract class GenerateDebugNetworkSecurityConfigTask : DefaultTask() {
    @get:Input
    abstract val customHost: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun generate() {
        val hosts = linkedSetOf("10.0.2.2", "127.0.0.1", "localhost")
        val override = customHost.orNull?.trim().orEmpty()
        if (override.isNotEmpty()) {
            if (!Regex("^[A-Za-z0-9._-]+$").matches(override)) {
                throw GradleException(
                    "Invalid DAWR_EMULATOR_HOST '$override'. Expected a hostname or IPv4 address.",
                )
            }
            hosts.add(override)
        }
        val xmlFile = outputDir.get().file("xml/network_security_config.xml").asFile
        xmlFile.parentFile.mkdirs()
        xmlFile.writeText(
            buildString {
                appendLine("""<?xml version="1.0" encoding="utf-8"?>""")
                appendLine("<network-security-config>")
                appendLine("""    <base-config cleartextTrafficPermitted="false" />""")
                appendLine("""    <domain-config cleartextTrafficPermitted="true">""")
                for (host in hosts) {
                    appendLine("""        <domain includeSubdomains="false">$host</domain>""")
                }
                appendLine("    </domain-config>")
                appendLine("</network-security-config>")
            },
        )
    }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Apply Google Services and Crashlytics only when a local, uncommitted
// google-services.json is present so CI debug, unit, and emulator builds
// succeed without committing Firebase config files.
val hasGoogleServicesConfig = file("google-services.json").exists()
if (hasGoogleServicesConfig) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
}

// Extract optional DAWR_EMULATOR_HOST from Flutter's base64-encoded dart-defines
// so debug builds on physical devices can reach a LAN emulator over HTTP without
// weakening release builds or allowing blanket cleartext traffic.
val debugEmulatorHost: String? = run {
    val rawDefines = project.findProperty("dart-defines") as? String ?: return@run null
    rawDefines
        .split(",")
        .mapNotNull { entry ->
            val trimmed = entry.trim()
            if (trimmed.isEmpty()) return@mapNotNull null
            runCatching { String(Base64.getDecoder().decode(trimmed), Charsets.UTF_8) }.getOrNull()
        }
        .firstOrNull { it.startsWith("DAWR_EMULATOR_HOST=") }
        ?.removePrefix("DAWR_EMULATOR_HOST=")
        ?.trim()
        ?.takeIf { it.isNotEmpty() }
}

// Load optional gitignored android/key.properties for release .jks signing
// (SC-14 / GW-10). Never commit keystores or signing credentials to Git.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val releaseKeystoreFile = if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
    val requiredKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    val missingKeys = requiredKeys.filter { key ->
        keystoreProperties.getProperty(key).isNullOrBlank()
    }
    if (missingKeys.isNotEmpty()) {
        throw GradleException(
            "key.properties is missing required keys: ${missingKeys.joinToString(", ")}.",
        )
    }
    val storePath = keystoreProperties.getProperty("storeFile").trim()
    val resolved = rootProject.file(storePath)
    if (!resolved.exists()) {
        throw GradleException(
            "Release keystore configured in key.properties was not found: $storePath",
        )
    }
    resolved
} else {
    null
}

android {
    namespace = "com.dawr.dawr"
    // permission_handler_android needs 37. This does not change targetSdk.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Supply a placeholder Crashlytics build ID when google-services.json is
    // absent so local emulator and CI debug builds initialize FirebaseApp
    // without throwing "The Crashlytics build ID is missing".
    if (!hasGoogleServicesConfig) {
        buildFeatures {
            resValues = true
        }
        defaultConfig.resValue(
            "string",
            "com.google.firebase.crashlytics.mapping_file_id",
            "00000000000000000000000000000000",
        )
    }

    defaultConfig {
        applicationId = "com.dawr.dawr"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // TR-17: v1 targets Android 8.0+ (API 26) phones and tablets.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKeystoreFile != null) {
            create("release") {
                storeFile = releaseKeystoreFile
                storePassword = keystoreProperties.getProperty("storePassword").trim()
                keyAlias = keystoreProperties.getProperty("keyAlias").trim()
                keyPassword = keystoreProperties.getProperty("keyPassword").trim()
            }
        }
    }

    buildTypes {
        release {
            // SC-14 / GW-10: Enable R8 code and resource shrinking for release builds.
            isMinifyEnabled = true
            isShrinkResources = true
            // Use gitignored key.properties release .jks signing when present; fall
            // back to debug signing solely for unsigned local/CI verification artifacts.
            signingConfig = if (releaseKeystoreFile != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

androidComponents {
    onVariants(selector().withBuildType("debug")) { variant ->
        val task = tasks.register<GenerateDebugNetworkSecurityConfigTask>(
            "generate${variant.name.replaceFirstChar(Char::uppercase)}NetworkSecurityConfig",
        ) {
            customHost.set(debugEmulatorHost ?: "")
        }
        variant.sources.res?.addGeneratedSourceDirectory(
            task,
            GenerateDebugNetworkSecurityConfigTask::outputDir,
        )
    }
}

flutter {
    source = "../.."
}
