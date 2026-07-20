import org.gradle.api.tasks.JavaExec
import org.gradle.jvm.tasks.Jar

plugins {
    `java-library`
    // smithy-jar applies smithy-base, builds the models under model/ and injects
    // them into the JAR under META-INF/smithy/ so the artifact is consumable as a
    // Smithy Maven dependency.
    id("software.amazon.smithy.gradle.smithy-jar") version "1.4.0"
    `maven-publish`
}

// group MUST match the JitPack coordinate prefix: com.github.<github-user>.
// Consumers reference this artifact as `com.github.ikonglong:smithy-common:<tag>`.
group = "com.github.ikonglong"

// JitPack maps the requested version (a git tag or `main-SNAPSHOT`) onto the built
// artifact, so this value is only a local default and does not need to be bumped
// per release while we publish via `main-SNAPSHOT`.
version = "0.2.1"

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

repositories {
    mavenCentral()
}

smithy {
    // The standalone CLI resolves the Maven dependency declared in
    // smithy-build.json. The Gradle plugin provides the same dependency on its
    // classpath, so it uses a configuration without a maven block.
    smithyBuildConfigs.set(project.files("smithy-build.gradle.json"))
}

dependencies {
    // Pin the Smithy CLI that builds/validates the models, matching the consumers'
    // CI (smithy 1.61.0).
    smithyCli("software.amazon.smithy:smithy-cli:1.61.0")

    // error.smithy uses `smithytranslate#contentType`. Declared as `api` so the
    // trait is on the model build classpath here AND propagated to consumers via
    // the published POM — Smithy resolves transitive Maven dependencies, so a
    // consumer only needs to depend on smithy-common.
    api("com.disneystreaming.smithy:smithytranslate-traits:0.5.11")
}

val jarTask = tasks.named<Jar>("jar")
val validateSmithyJar by tasks.registering(JavaExec::class) {
    group = "verification"
    description = "Validates the packaged Smithy model without loading smithy-build.json."
    dependsOn(jarTask)
    classpath = configurations.named("smithyCli").get() + configurations.named("runtimeClasspath").get()
    mainClass.set("software.amazon.smithy.cli.SmithyCli")

    doFirst {
        setArgs(
            listOf(
                "validate",
                "--no-config",
                "--discover-classpath",
                configurations.named("runtimeClasspath").get().asPath,
                "--severity",
                "DANGER",
                jarTask.get().archiveFile.get().asFile.absolutePath,
            ),
        )
    }
}

// smithy-jar's built-in validation always loads ./smithy-build.json. That
// configuration intentionally contains CLI-only Maven resolution settings.
// Validate the same packaged JAR above with --no-config instead.
afterEvaluate {
    tasks.named("smithyJarValidate") {
        enabled = false
    }
}

tasks.named("check") {
    dependsOn(validateSmithyJar)
}

publishing {
    publications {
        create<MavenPublication>("maven") {
            from(components["java"])
        }
    }
}
