# Construction : docker build apps/api (contexte : le dossier de l'application)
FROM eclipse-temurin:25-jdk AS build
WORKDIR /app
COPY gradlew settings.gradle.kts build.gradle.kts gradle.lockfile ./
COPY gradle gradle
RUN ./gradlew --no-daemon dependencies --configuration runtimeClasspath
COPY src src
# Les tests tournent en CI, avant la construction de l'image
RUN ./gradlew --no-daemon bootJar \
	&& cp build/libs/*.jar app.jar \
	&& java -Djarmode=tools -jar app.jar extract --layers --destination extracted

FROM eclipse-temurin:25-jre
WORKDIR /app
RUN useradd --system --no-create-home --shell /usr/sbin/nologin api
COPY --from=build /app/extracted/dependencies/ ./
COPY --from=build /app/extracted/spring-boot-loader/ ./
COPY --from=build /app/extracted/snapshot-dependencies/ ./
COPY --from=build /app/extracted/application/ ./
USER api
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
