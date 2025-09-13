// Top-level build file for the Android part of your Flutter app (Kotlin DSL)

// Do NOT pin versions here — they’re provided via settings.gradle(.kts)
plugins {
    id("com.android.application") apply false
    id("org.jetbrains.kotlin.android") apply false
}

// Optional repo config (safe)
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// (Optional) keep your custom build dir mapping
val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}