import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signing key is never in this repository. On GitHub Actions it
// arrives from the ANDROID_KEYSTORE_BASE64 secret as a temporary file, with its
// passwords in environment variables. On my own computer it can be described in
// android/key.properties, which .gitignore keeps out of git.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

fun signingValue(env: String, key: String): String? {
    val fromEnv = System.getenv(env)
    if (!fromEnv.isNullOrBlank()) {
        return fromEnv
    }
    return keystoreProperties.getProperty(key)?.takeIf { it.isNotBlank() }
}

val releaseStoreFile: String? = signingValue("FIC_KEYSTORE_PATH", "storeFile")

android {
    namespace = "com.fictracker.fic_tracker"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.fictracker.fic_tracker"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The analyzer and the tests check this app's code. The Android release
    // lint task is turned off because it crashes inside a plugin.
    lint {
        checkReleaseBuilds = false
        checkDependencies = false
        abortOnError = false
    }

    signingConfigs {
        create("release") {
            // Every APK from now on uses this one key, so a newer version
            // installs over the old one and my library stays in place.
            if (releaseStoreFile != null) {
                storeFile = file(releaseStoreFile)
                storePassword = signingValue("FIC_KEYSTORE_PASSWORD", "storePassword")
                keyAlias = signingValue("FIC_KEY_ALIAS", "keyAlias")
                keyPassword = signingValue("FIC_KEY_PASSWORD", "keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Without the key, a build still works on a fresh computer, signed
            // with the debug key. The release workflow refuses to publish one.
            signingConfig = if (releaseStoreFile != null) {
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

flutter {
    source = "../.."
}
