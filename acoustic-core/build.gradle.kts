plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "com.example.microsonarapp.core"
    compileSdk = 35

    defaultConfig { minSdk = 28 }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }
}

dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.17.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    implementation("com.github.wendykierp:JTransforms:3.1")

    testImplementation(libs.junit)
    testImplementation("org.json:json:20240303")
    testImplementation("com.github.erosb:everit-json-schema:1.14.4")
}
