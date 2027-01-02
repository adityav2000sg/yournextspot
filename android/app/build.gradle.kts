plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "com.adityavaidya.chili"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.adityavaidya.chili"
        minSdk = 26
        targetSdk = 36
        versionCode = (project.findProperty("chiliVersionCode") as String?)?.toInt() ?: 1
        versionName = "1.3.1"
        // Google sign-in: the WEB OAuth client ID from Google Cloud (Credentials). Empty hides the Google button.
        buildConfigField("String", "GOOGLE_WEB_CLIENT_ID", "\"${project.findProperty("googleWebClientId") ?: ""}\"")
        // Sample-data mode for screenshots: debug builds, and QA release builds made with -PchiliQa=true (never shipped).
        buildConfigField("boolean", "DEMO_ALLOWED", "${project.hasProperty("chiliQa")}")
        buildConfigField("String", "API_BASE", "\"https://server-production-86e3bd3e.up.railway.app\"")
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (project.hasProperty("chiliQa")) signingConfig = signingConfigs.getByName("debug")
        }
        debug {
            applicationIdSuffix = ".debug"
            buildConfigField("boolean", "DEMO_ALLOWED", "true")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    packaging { resources.excludes += "/META-INF/{AL2.0,LGPL2.1}" }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2025.09.00")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")

    implementation("androidx.core:core-ktx:1.16.0")
    // Friends checked a few times a day while Chili is closed (FriendWatch).
    implementation("androidx.work:work-runtime-ktx:2.10.1")
    implementation("com.google.zxing:core:3.5.3")
    implementation("androidx.core:core-splashscreen:1.0.1")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.2")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.2")
    implementation("androidx.navigation:navigation-compose:2.9.0")
    implementation("androidx.datastore:datastore-preferences:1.1.7")
    implementation("androidx.browser:browser:1.8.0")
    implementation("com.google.android.play:app-update-ktx:2.1.0")

    implementation("androidx.credentials:credentials:1.5.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.5.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.1.1")
    implementation("com.google.android.gms:play-services-location:21.3.0")
    // Clink: two phones at one table find each other. Free, and nothing goes through the internet.
    implementation("com.google.android.gms:play-services-nearby:19.3.0")

    implementation("com.squareup.okhttp3:okhttp:5.1.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-play-services:1.10.2")
    implementation("io.coil-kt.coil3:coil-compose:3.3.0")
    // Backdrop blur for the iPhone's glass (tab bar, sheets): Compose has none of its own.
    implementation("dev.chrisbanes.haze:haze:1.6.10")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.3.0")
    // Reading a receipt: Google's free text reader and paper scanner, both on the phone (Vision and VisionKit on the iPhone).
    // When and where a photo was taken, HEIC included.
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1")
    implementation("org.maplibre.gl:android-sdk:11.13.5")
}
