plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "golfai.capture"
    compileSdk = 35
    defaultConfig {
        applicationId = "golfai.capture"
        minSdk = 29 // thermal status API
        targetSdk = 35
        versionCode = 1
        versionName = "0.1-mvp"
        ndk { abiFilters += "arm64-v8a" } // mid-range phones and this Mac's emulator
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    androidResources { noCompress += "task" } // MediaPipe maps the model straight from the APK
}

dependencies {
    implementation(project(":shared"))
    implementation("com.google.mediapipe:tasks-vision:1.2.2")
    implementation("com.google.ai.edge.litert:litert:1.0.1") // experimental SwingNet step (SwingNetRunner); unused without its asset files
}
