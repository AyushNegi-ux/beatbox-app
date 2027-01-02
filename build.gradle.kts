// Top-level build file where you can add configuration options common to all sub-projects/modules.
plugins {
    id("com.android.application") version "8.10.1" apply false
    id("com.android.library") version "8.10.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.10" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.4.10" apply false
    id("org.jetbrains.kotlin.plugin.serialization") version "2.4.10" apply false
    id("org.jetbrains.kotlin.jvm") version "2.4.10" apply false
    id("org.jetbrains.kotlin.multiplatform") version "2.4.10" apply false
    id("org.jetbrains.compose") version "1.12.2" apply false
}

val robolectricRuntimes =
    listOf(
        "11-robolectric-6757853-i7",
        "15-robolectric-13954326-i7",
    ).mapIndexed { index, version ->
        configurations
            .create("robolectricSdk$index") {
                isTransitive = false
            }.also { configuration ->
                dependencies.add(
                    configuration.name,
                    "org.robolectric:android-all-instrumented:$version",
                )
            }
    }
val robolectricSdkDir =
    tasks.register<org.gradle.api.tasks.Sync>("robolectricSdkDir") {
        from(robolectricRuntimes)
        into(layout.buildDirectory.dir("robolectric-sdk"))
    }
subprojects {
    tasks.withType<org.gradle.api.tasks.testing.Test>().configureEach {
        dependsOn(robolectricSdkDir)
        systemProperty("robolectric.offline", "true")
        systemProperty(
            "robolectric.dependency.dir",
            rootProject.layout.buildDirectory
                .dir("robolectric-sdk")
                .get()
                .asFile.absolutePath,
        )
    }
}
