plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Build a parallel-install QA APK with ORG_GRADLE_PROJECT_qdonePreview=true.
// Use the separate V3 ID when the original Preview signing key is not available.
// Production uses the final QBiX application ID. Old installs migrate by JSON;
// the Preview package IDs and native implementation namespace stay stable.
val qdonePreviewV3 = providers.gradleProperty("qdonePreviewV3").orNull == "true"
val qdonePreview = providers.gradleProperty("qdonePreview").orNull == "true"
// Optional native inference. The model weights are never bundled in the APK.
val keeperLite = providers.gradleProperty("qdoneKeeperLite").orNull == "true"
// The shipped production release requires an explicitly configured production signer.
val requireProductionSigning = providers.gradleProperty("qdoneProductionRelease").orNull == "true"
val previewSigningKeys = listOf(
    "QDONE_PREVIEW_KEYSTORE",
    "QDONE_PREVIEW_STORE_PASSWORD",
    "QDONE_PREVIEW_KEY_ALIAS",
    "QDONE_PREVIEW_KEY_PASSWORD",
)
val previewSigning = previewSigningKeys.associateWith {
    providers.environmentVariable(it).orNull
}
val hasPreviewSigning = qdonePreviewV3 && previewSigning.values.any { it != null }
if (hasPreviewSigning) {
    require(previewSigning.values.all { !it.isNullOrBlank() }) {
        "Set all QDONE_PREVIEW signing variables, or clear all for a debug-signed local test."
    }
    require(file(previewSigning.getValue("QDONE_PREVIEW_KEYSTORE")!!).isFile) {
        "QDONE_PREVIEW_KEYSTORE must identify an existing private local keystore."
    }
}
val releaseSigningKeys = listOf(
    "QDONE_RELEASE_KEYSTORE",
    "QDONE_RELEASE_STORE_PASSWORD",
    "QDONE_RELEASE_KEY_ALIAS",
    "QDONE_RELEASE_KEY_PASSWORD",
)
val releaseSigning = releaseSigningKeys.associateWith {
    providers.environmentVariable(it).orNull
}
val hasReleaseSigning = !qdonePreview && !qdonePreviewV3 && releaseSigning.values.any { it != null }
if (hasReleaseSigning) {
    require(releaseSigning.values.all { !it.isNullOrBlank() }) {
        "Set all QDONE_RELEASE signing variables, or clear all for a local debug-signed build."
    }
    require(file(releaseSigning.getValue("QDONE_RELEASE_KEYSTORE")!!).isFile) {
        "QDONE_RELEASE_KEYSTORE must identify an existing private local keystore."
    }
}
require(!requireProductionSigning || (!qdonePreview && !qdonePreviewV3)) {
    "Production release must use the QBiX application ID, not Preview flags."
}
require(!requireProductionSigning || keeperLite) {
    "Production release must include KEEPER Lite."
}
require(!requireProductionSigning || hasReleaseSigning) {
    "Set QDONE_RELEASE signing variables for a production release build."
}

android {
    sourceSets.getByName("main") {
        java.srcDirs(if (keeperLite) "src/keeperOn/java" else "src/keeperOff/java",
            if (keeperLite) "src/keeperOn/kotlin" else "src/keeperOff/kotlin")
    }
    // This is the native class/resource namespace, NOT the installed application ID.
    // Keeping it preserves explicit manifest component and Preview alias identities.
    namespace = "com.volkoweb.qdone"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"
    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/tinyasr/CMakeLists.txt")
            version = "3.22.1"
        }
    }
    // Keep the pre-compressed TinyASR/Silero assets byte-for-byte; .qgz avoids
    // AGP/aapt treating them as Android .gz assets and unpacking them.
    androidResources.noCompress += "qgz"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = when {
            qdonePreviewV3 -> "com.volkoweb.qdone.preview.v3"
            qdonePreview -> "com.volkoweb.qdone.preview"
            else -> "com.qbix.qdone"
        }
        manifestPlaceholders["qdoneAppLabel"] = when {
            qdonePreviewV3 -> "QDone 0.6 Preview"
            qdonePreview -> "QDone Preview"
            else -> "QDone"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (hasPreviewSigning) {
        signingConfigs.create("stablePreview") {
            storeFile = file(previewSigning.getValue("QDONE_PREVIEW_KEYSTORE")!!)
            storePassword = previewSigning.getValue("QDONE_PREVIEW_STORE_PASSWORD")
            keyAlias = previewSigning.getValue("QDONE_PREVIEW_KEY_ALIAS")
            keyPassword = previewSigning.getValue("QDONE_PREVIEW_KEY_PASSWORD")
        }
    }
    if (hasReleaseSigning) {
        signingConfigs.create("production") {
            storeFile = file(releaseSigning.getValue("QDONE_RELEASE_KEYSTORE")!!)
            storePassword = releaseSigning.getValue("QDONE_RELEASE_STORE_PASSWORD")
            keyAlias = releaseSigning.getValue("QDONE_RELEASE_KEY_ALIAS")
            keyPassword = releaseSigning.getValue("QDONE_RELEASE_KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            if (keeperLite) proguardFiles("keeper-rules.pro")
            proguardFiles("voice-rules.pro")
            // The Preview key is never used for the production application ID.
            // Local debug builds may fall back to debug signing; the release
            // build script requires QDONE_RELEASE_* via qdoneProductionRelease.
            signingConfig = signingConfigs.getByName(
                when {
                    hasPreviewSigning -> "stablePreview"
                    hasReleaseSigning -> "production"
                    else -> "debug"
                },
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    if (keeperLite) implementation("com.microsoft.onnxruntime:onnxruntime-android:1.22.0")
    // Same AndroidX release as locked workmanager_android 0.9.0+2.
    implementation("androidx.work:work-runtime:2.10.2")
    testImplementation("junit:junit:4.13.2")
    // Android provides org.json at runtime; local JVM tests need a real implementation.
    testImplementation("org.json:json:20240303")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
