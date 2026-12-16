plugins {
	java
	jacoco
	id("org.springframework.boot") version "4.2.0"
	id("io.spring.dependency-management") version "1.1.7"
	id("com.diffplug.spotless") version "8.12.0"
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
	implementation("org.springframework.boot:spring-boot-starter-webmvc")
	testImplementation("org.springframework.boot:spring-boot-starter-actuator-test")
	testImplementation("org.springframework.boot:spring-boot-starter-webmvc-test")
	testRuntimeOnly("org.junit.platform:junit-platform-launcher")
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
		// Exclusions de la mesure : docs/spec.md, section 6.7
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

// Seul le jar exécutable est produit (le Dockerfile attend un unique fichier dans build/libs).
tasks.jar {
	enabled = false
}
