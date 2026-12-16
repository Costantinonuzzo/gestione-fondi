import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Chiave di firma per il Play Store: android/key.properties (mai nel repo) con
// storeFile, storePassword, keyAlias, keyPassword. La CI lo scrive dai secret;
// senza il file si firma con la chiave di debug, come sempre.
val chiaveFirma = Properties()
val fileChiaveFirma = rootProject.file("key.properties")
if (fileChiaveFirma.exists()) {
    FileInputStream(fileChiaveFirma).use { chiaveFirma.load(it) }
}

android {
    namespace = "it.gestionefondi.gestione_fondi"
    // flutter_local_notifications 23 richiede almeno la 37
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // richiesto dalle notifiche programmate (flutter_local_notifications)
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "it.gestionefondi.gestione_fondi"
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
        // ID dell'app AdMob: variabile d'ambiente ADMOB_APP_ID (la CI la prende dal
        // secret del repo); se manca, l'ID di prova di Google (annunci "Test Ad").
        manifestPlaceholders["admobAppId"] =
            System.getenv("ADMOB_APP_ID")?.takeIf { it.isNotBlank() }
                ?: "ca-app-pub-3940256099942544~3347511713"
    }

    // Il controllo lint "vital" della release si blocca su image_picker_android
    // (errore interno di lint, NoSuchMethodError in JavaDocParser): non serve per l'APK.
    lint {
        checkReleaseBuilds = false
    }

    signingConfigs {
        if (fileChiaveFirma.exists()) {
            create("release") {
                storeFile = file(chiaveFirma["storeFile"] as String)
                storePassword = chiaveFirma["storePassword"] as String
                keyAlias = chiaveFirma["keyAlias"] as String
                keyPassword = chiaveFirma["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // con key.properties la chiave di rilascio (Play Store), altrimenti quella di debug
            signingConfig = if (fileChiaveFirma.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // tema AppCompat: lo chiede local_auth per il riquadro dell'impronta (chiaro/scuro, Android 8 e prima)
    implementation("androidx.appcompat:appcompat:1.7.0")
}
