plugins {
    kotlin("jvm") version "2.3.0"
    application
}

group = "cz.schrek"
version = "1.0-SNAPSHOT"

repositories {
    mavenCentral()
}

dependencies {
    testImplementation(kotlin("test"))
}

kotlin {
    jvmToolchain(21)
}

application {
    mainClass.set("cz.schrek.MainKt")
}

tasks.test {
    useJUnitPlatform()
}
