plugins {
    id("com.google.gms.google-services")
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "vn.rentcam.rentcam"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }


    // Keep VNPT's embedded on-device models uncompressed.
    androidResources.noCompress += "bic"
    buildFeatures.viewBinding = true

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "vn.rentcam.rentcam"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}


flutter {
    source = "../.."
}

dependencies {
    // Reference the supplied SDK in place; never copy/edit the vendor directory.
    val vnptSdk = file("../../../vnpt-android-sdk/eKYC_SDK_AND_v3.7.4")
    implementation(files(vnptSdk.resolve("ekyc_sdk-release-v3.7.4.aar")))
    implementation(files(vnptSdk.resolve("scanqr_ic_sdk-release-v1.0.6.aar")))
    // Dependencies from page 8; Gradle retains newer versions already in the app.
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("androidx.core:core:1.9.0")
    implementation("androidx.constraintlayout:constraintlayout:2.0.4")
    implementation("com.google.code.gson:gson:2.8.6")
    implementation("com.squareup.okhttp3:okhttp:4.9.0")
    implementation("org.bouncycastle:bcpkix-jdk15on:1.67")
    implementation("me.dm7.barcodescanner:zxing:1.9.8") {
        // Its core module only references legacy annotations, not support-v4 APIs.
        // Keep AndroidX; remove the obsolete Support bundle on this branch only.
        exclude(group = "com.android.support", module = "support-v4")
    }
    implementation("com.airbnb.android:lottie:5.0.1")
}
