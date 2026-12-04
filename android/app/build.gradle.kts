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

    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        applicationId = "com.readlist.panel"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appAuthRedirectScheme"] = "com.readlist.panel"
    }

    val releaseProperties = Properties()
    val releasePropertiesFile = rootProject.file("key.properties")
    if (releasePropertiesFile.isFile) {
        releasePropertiesFile.inputStream().use(releaseProperties::load)
    }
    val uploadStoreFile =
        releaseProperties.getProperty("storeFile")?.let { file(it) }
    val hasUploadSigning = uploadStoreFile?.isFile == true &&
        listOf("storePassword", "keyAlias", "keyPassword")
            .all { !releaseProperties.getProperty(it).isNullOrBlank() }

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
            signingConfig = if (hasUploadSigning) {
                signingConfigs.getByName("releaseUpload")
            } else {
                // Local sideload builds remain installable without Play credentials.
                signingConfigs.getByName("debug")
            }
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

    sourceSets {
        getByName("sideload").java {
            srcDir("src/main/kotlin/com/readlist/panel/ext")
            srcDir("src/main/kotlin/eu")
            srcDir("src/main/kotlin/mihon")
            srcDir("src/main/kotlin/tachiyomi")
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
    implementation("androidx.appcompat:appcompat:1.7.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json-okio:1.13.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-protobuf:1.13.0")
    implementation("com.squareup.okhttp3:okhttp:5.5.1")
    implementation("com.squareup.okhttp3:okhttp-brotli:5.5.1")
    implementation("com.squareup.okhttp3:okhttp-zstd:5.5.1")
    implementation("com.squareup.okio:okio:3.18.2")
    implementation("org.jsoup:jsoup:1.24.1")
    implementation("io.reactivex:rxjava:1.3.8")
    implementation("uy.kohesive.injekt:injekt-core:1.16.1")
    implementation("androidx.preference:preference-ktx:1.2.1")
}
