plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.factupos.apps"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures { buildConfig = true }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.factupos.apps"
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
        // De dónde se entera de que hay versión nueva (Actualizar.java). En pruebas: CATALOGO_PRUEBA.
        buildConfigField("String", "CATALOGO", "\"${System.getenv("CATALOGO_PRUEBA") ?: "https://soportereal.com/descarga/catalogo_android.php"}\"")
    }

    // La keystore de la CASA (la misma de FactuPOS Print y FactuSuper) llega por variables de entorno (secrets de GitHub en el CI).
    // Android exige la MISMA firma para actualizar encima; sin keystore (compilando a mano) sale con la debug.
    val ksPath = System.getenv("ANDROID_KEYSTORE_PATH")
    val hayKs = !ksPath.isNullOrEmpty() && file(ksPath).exists()
    signingConfigs {
        if (hayKs) {
            create("release") {
                storeFile = file(ksPath!!)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hayKs) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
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
    // FileProvider para entregarle el APK bajado al instalador de Android.
    implementation("androidx.core:core:1.13.1")
}
