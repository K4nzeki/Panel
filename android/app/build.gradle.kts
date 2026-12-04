import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.readlist.panel"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    flavorDimensions += "store"
    productFlavors {
        create("play") {
            dimension = "store"
            proguardFiles("proguard-rules.pro")
        }
        create("sideload") {
            dimension = "store"
            proguardFiles("src/sideload/proguard-rules.pro")
        }
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.readlist.panel"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appAuthRedirectScheme"] = "com.readlist.panel"
    }

    signingConfigs {
        create("releaseUpload") {
            val propsFile = rootProject.file("key.properties")
            if (propsFile.exists()) {
                val props = Properties()
                propsFile.inputStream().use { props.load(it) }
                props.getProperty("storeFile")?.let { storeFile = file(it) }
                props.getProperty("storePassword")?.let { storePassword = it }
                props.getProperty("keyAlias")?.let { keyAlias = it }
                props.getProperty("keyPassword")?.let { keyPassword = it }
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("releaseUpload")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/LICENSE.md",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
                "META-INF/NOTICE.md",
                "META-INF/README.md",
                "META-INF/versions/9/OSGI-INF/MANIFEST.MF",
                "kotlin-tooling-metadata.json",
            )
        }
    }
}

kotlin {
    sourceSets {
        getByName("main") {
            kotlin.exclude("com/readlist/panel/ext/**")
            kotlin.exclude("eu/kanade/**")
            kotlin.exclude("mihon/**")
            kotlin.exclude("tachiyomi/**")
        }
        getByName("sideload") {
            kotlin.srcDir("src/main/kotlin/com/readlist/panel/ext")
            kotlin.srcDir("src/main/kotlin/eu")
            kotlin.srcDir("src/main/kotlin/mihon")
            kotlin.srcDir("src/main/kotlin/tachiyomi")
        }
    }
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.appcompat:appcompat:1.7.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    add("sideloadImplementation", "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    add("sideloadImplementation", "org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    add("sideloadImplementation", "org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    add("sideloadImplementation", "org.jetbrains.kotlinx:kotlinx-serialization-json-okio:1.13.0")
    add("sideloadImplementation", "org.jetbrains.kotlinx:kotlinx-serialization-protobuf:1.13.0")
    add("sideloadImplementation", "com.squareup.okhttp3:okhttp:5.5.1")
    add("sideloadImplementation", "com.squareup.okhttp3:okhttp-brotli:5.5.1")
    add("sideloadImplementation", "com.squareup.okhttp3:okhttp-zstd:5.5.1")
    add("sideloadImplementation", "com.squareup.okio:okio:3.18.2")
    add("sideloadImplementation", "org.jsoup:jsoup:1.24.1")
    add("sideloadImplementation", "io.reactivex:rxjava:1.3.8")
    add("sideloadImplementation", "uy.kohesive.injekt:injekt-core:1.16.1")
    add("sideloadImplementation", "androidx.preference:preference-ktx:1.2.1")
}
