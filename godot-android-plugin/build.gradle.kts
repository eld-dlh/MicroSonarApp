plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "com.microsonar.godotbridge"
    compileSdk = 35

    defaultConfig { minSdk = 28 }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }
}

dependencies {
    compileOnly("org.godotengine:godot:4.7.2.stable")
    implementation(project(":acoustic-core"))
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}

val gameAddonRoot = rootProject.file("MicroSonarGame/addons/MicroSonarAcousticBridge/bin")

tasks.register<Copy>("packageGodotDebugAars") {
    dependsOn("assembleDebug", ":acoustic-core:assembleDebug")
    into(gameAddonRoot)
    from(layout.buildDirectory.file("outputs/aar/godot-android-plugin-debug.aar")) {
        into("debug")
        rename { "MicroSonarAcousticBridge-debug.aar" }
    }
    from(project(":acoustic-core").layout.buildDirectory.file("outputs/aar/acoustic-core-debug.aar")) {
        into("debug")
        rename { "MicroSonarAcousticCore-debug.aar" }
    }
}

tasks.register<Copy>("packageGodotReleaseAars") {
    dependsOn("assembleRelease", ":acoustic-core:assembleRelease")
    into(gameAddonRoot)
    from(layout.buildDirectory.file("outputs/aar/godot-android-plugin-release.aar")) {
        into("release")
        rename { "MicroSonarAcousticBridge-release.aar" }
    }
    from(project(":acoustic-core").layout.buildDirectory.file("outputs/aar/acoustic-core-release.aar")) {
        into("release")
        rename { "MicroSonarAcousticCore-release.aar" }
    }
}
