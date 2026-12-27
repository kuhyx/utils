// The plugin's Kotlin code and its unit tests as a plain JVM project. The
// Android Gradle plugin is left out: its MockableJarTransform fails on the
// android.jar of the SDK here, and Robolectric needs no mockable jar.
// scripts/test_android.sh gives the properties.
plugins {
    kotlin("jvm") version "2.4.20"
}

val packageDir: String by project
val androidJar: String by project
val engine: String by project

repositories {
    mavenCentral()
    maven("https://storage.googleapis.com/download.flutter.io") {
        content { includeGroup("io.flutter") }
    }
    google()
}

kotlin {
    jvmToolchain(21)
    sourceSets {
        main { kotlin.srcDir("$packageDir/android/src/main/kotlin") }
        test { kotlin.srcDir("$packageDir/android/src/test/kotlin") }
    }
}

// Robolectric needs androidx.test:monitor, which comes as an AAR only.
val aar: Configuration by configurations.creating { isTransitive = false }
val monitorClasses by tasks.registering(Copy::class) {
    from({ aar.map { zipTree(it) } }) { include("classes.jar") }
    into(layout.buildDirectory.dir("aar"))
}

dependencies {
    aar("androidx.test:monitor:1.8.0@aar")
    testRuntimeOnly(files(layout.buildDirectory.file("aar/classes.jar")) { builtBy(monitorClasses) })
    implementation("io.flutter:flutter_embedding_debug:1.0.0-$engine") { isTransitive = false }
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
    // Last on the class path: Robolectric brings its own android classes.
    compileOnly(files(androidJar))
    testCompileOnly(files(androidJar))
    testRuntimeOnly(files(androidJar))
}

tasks.test {
    useJUnit()
    // Robolectric reaches into FileDescriptor.
    jvmArgs(listOf("java.io", "java.lang", "sun.nio.ch").map { "--add-opens=java.base/$it=ALL-UNNAMED" })
    testLogging {
        events("failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
    afterSuite(
        KotlinClosure2<TestDescriptor, TestResult, Unit>({ suite, result ->
            if (suite.parent == null) {
                println("${result.resultType}: ${result.successfulTestCount} of ${result.testCount} tests passed")
            }
        }),
    )
}
