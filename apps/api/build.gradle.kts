plugins {
	java
	jacoco
	id("org.springframework.boot") version "4.2.1"
	id("io.spring.dependency-management") version "1.1.7"
	id("com.diffplug.spotless") version "8.12.0"
	id("org.springdoc.openapi-gradle-plugin") version "2.1.0"
	id("org.sonarqube") version "7.6.0.18749"
}

group = "app.wherely"
version = "0.0.1-SNAPSHOT"

java {
	toolchain {
		languageVersion = JavaLanguageVersion.of(25)
	}
}

repositories {
	mavenCentral()
}

dependencies {
	implementation("org.springframework.boot:spring-boot-starter-actuator")
	implementation("org.springframework.boot:spring-boot-starter-data-jpa")
	implementation("org.springframework.boot:spring-boot-starter-liquibase")
	implementation("org.springframework.boot:spring-boot-starter-security")
	implementation("org.springframework.boot:spring-boot-starter-validation")
	implementation("org.springframework.boot:spring-boot-starter-webmvc")
	implementation("org.springdoc:springdoc-openapi-starter-webmvc-api:3.3.0")
	runtimeOnly("org.postgresql:postgresql")
	testImplementation("org.springframework.boot:spring-boot-starter-actuator-test")
	testImplementation("org.springframework.boot:spring-boot-starter-security-test")
	testImplementation("org.springframework.boot:spring-boot-starter-webmvc-test")
	testImplementation("org.springframework.boot:spring-boot-testcontainers")
	testImplementation("org.testcontainers:testcontainers-postgresql")
	testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

// Versions figées dans gradle.lockfile, y compris celles des dépendances indirectes.
// Après un changement de dépendance : ./gradlew dependencies --write-locks
dependencyLocking {
	lockAllConfigurations()
}

tasks.withType<Test> {
	useJUnitPlatform()
}

tasks.test {
	finalizedBy(tasks.jacocoTestReport)
}

// SonarCloud lit la couverture dans le rapport XML.
tasks.jacocoTestReport {
	reports {
		xml.required = true
	}
}

// Analyse lancée par la CI (.github/workflows/api.yml), avec SONAR_TOKEN dans l'environnement.
sonar {
	properties {
		property("sonar.host.url", "https://sonarcloud.io")
		property("sonar.organization", "olivierbretaud")
		property("sonar.projectKey", "olivierbretaud_wherely_api")
		// Exclusions de la mesure : cahier des charges (Notion), section 6.7
		property("sonar.coverage.exclusions", "**/ApiApplication.java,**/engine/config/**,**/dto/**")
	}
}

// spotlessCheck est rattaché à check par le plugin : ./gradlew build échoue si un fichier est mal formaté.
spotless {
	java {
		palantirJavaFormat()
		removeUnusedImports()
		importOrder()
		trimTrailingWhitespace()
		endWithNewline()
	}
}

// ./gradlew generateOpenApiDocs : démarre l'API et écrit le contrat dans openapi.json, versionné.
// Demande le PostgreSQL de infra/docker-compose.dev.yml, comme bootRun.
// Port dédié, pour ne pas gêner une API déjà lancée ; api-docs est désactivé hors de cette tâche.
val openApiPort = 18080

openApi {
	apiDocsUrl = "http://localhost:$openApiPort/v3/api-docs"
	outputDir = layout.buildDirectory.dir("openapi")
	outputFileName = "openapi.json"
	customBootRun {
		args = listOf("--server.port=$openApiPort", "--springdoc.api-docs.enabled=true")
	}
}

// Copie hors de build/ : le plugin déclare tout outputDir comme sortie, ce qui gênerait Spotless dans apps/api.
tasks.generateOpenApiDocs {
	val generated = layout.buildDirectory.file("openapi/openapi.json")
	val contract = layout.projectDirectory.file("openapi.json")
	// Toujours régénérer, même si openapi.json a été modifié à la main
	outputs.upToDateWhen { false }
	doLast {
		contract.asFile.writeText(generated.get().asFile.readText().trimEnd() + "\n")
	}
}

// Seul le jar exécutable est produit (le Dockerfile attend un unique fichier dans build/libs).
tasks.jar {
	enabled = false
}
