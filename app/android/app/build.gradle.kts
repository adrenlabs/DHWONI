import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is read from android/key.properties, which is git-ignored and
// never committed. If that file is absent there is no release signing config at
// all, and a release build fails loudly rather than quietly signing with the
// debug key: a debug-signed release cannot be uploaded to Play and cannot be
// updated later, so producing one silently is worse than producing nothing.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "com.adrenlabs.dhwoni"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.adrenlabs.dhwoni"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // AAudio low-latency output requires API 26; 30 is the practical floor
        // for a media app that also needs scoped storage behaviour.
        minSdk = 30
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // ABIs are not pinned here: Flutter's own target-platform selection
        // (android-arm, android-arm64, android-x64) drives both the Dart engine
        // split and CMake, and an explicit ndk.abiFilters conflicts with
        // `flutter build apk --split-per-abi`.
        externalNativeBuild {
            cmake {
                arguments += listOf("-DANDROID_STL=c++_shared")
                cppFlags += listOf("-std=c++20")
            }
        }
    }

    externalNativeBuild {
        cmake {
            // Reuses the engine's own CMake project; nothing is duplicated here.
            path = file("${projectDir}/../../../engine/CMakeLists.txt")
            version = "3.22.1+"
            buildStagingDirectory = file("${projectDir}/../../../engine/build-gradle")
        }
    }

    packaging {
        jniLibs {
            // The engine's shared object is produced by the CMake build; keep it
            // uncompressed so AAudio can mmap it at start-up.
            useLegacyPackaging = false
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // R8 code shrinking is off for 1.0.0: it is not needed for correctness,
            // and R8 exhausts Metaspace while processing the Flutter embedding plus
            // Kotlin on a 2 GB build machine. Revisit on a larger runner.
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = if (hasReleaseKeystore) signingConfigs.getByName("release") else null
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

// Last line of defence: a release build without a keystore stops with an
// explanation instead of emitting a debug-signed artifact that looks like a
// release.
gradle.taskGraph.whenReady {
    val wantsRelease = allTasks.any { it.name.contains("Release") }
    if (wantsRelease && !hasReleaseKeystore) {
        throw GradleException(
            "No release keystore configured. Create android/key.properties with " +
                "storeFile, storePassword, keyAlias and keyPassword (see " +
                "docs/RELEASE_NOTES.md). Refusing to build a release that would be " +
                "signed with the debug key."
        )
    }
}
