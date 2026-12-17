package app.wherely;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;

/**
 * Port de PostgreSQL réglé dans infra/.env (WHR-140). Les chemins des .env dépendent du dossier de
 * lancement, figé au démarrage de Java : la configuration est donc lue dans un autre processus.
 */
class LocalPortConfigurationTests {

    private static final String RESULT = "url=";

    @TempDir
    private Path repository;

    @BeforeEach
    void createFolders() throws IOException {
        Files.createDirectories(repository.resolve("apps/api"));
        Files.createDirectories(repository.resolve("infra"));
    }

    @Test
    void defaultPortWithoutAnyFile() throws Exception {
        assertThat(datasourceUrl()).isEqualTo("jdbc:postgresql://localhost:5432/wherely");
    }

    @Test
    void portFromInfraFile() throws Exception {
        Files.writeString(repository.resolve("infra/.env"), "POSTGRES_PORT=5433\n");

        assertThat(datasourceUrl()).isEqualTo("jdbc:postgresql://localhost:5433/wherely");
    }

    @Test
    void infraFileWinsOverApiFile() throws Exception {
        Files.writeString(repository.resolve("apps/api/.env"), "POSTGRES_PORT=5432\n");
        Files.writeString(repository.resolve("infra/.env"), "POSTGRES_PORT=5433\n");

        assertThat(datasourceUrl()).isEqualTo("jdbc:postgresql://localhost:5433/wherely");
    }

    private String datasourceUrl() throws IOException, InterruptedException {
        var output = repository.resolve("output.txt");
        var builder = new ProcessBuilder(
                        Path.of(System.getProperty("java.home"), "bin", "java").toString(),
                        "-cp",
                        System.getProperty("java.class.path"),
                        PrintDatasourceUrl.class.getName())
                .directory(repository.resolve("apps/api").toFile())
                .redirectErrorStream(true)
                .redirectOutput(output.toFile());
        // Les réglages du poste ne doivent pas changer le résultat
        builder.environment()
                .keySet()
                .removeIf(name ->
                        name.startsWith("POSTGRES_") || name.startsWith("SPRING_") || name.equals("DATABASE_URL"));
        var process = builder.start();
        try {
            assertThat(process.waitFor(60, TimeUnit.SECONDS)).isTrue();
        } finally {
            process.destroyForcibly();
        }

        var lines = Files.readAllLines(output);
        return lines.stream()
                .filter(line -> line.startsWith(RESULT))
                .map(line -> line.substring(RESULT.length()))
                .findFirst()
                .orElseThrow(() -> new AssertionError(String.join("\n", lines)));
    }

    /** Lit application.yml sans démarrer l'API : ni base, ni serveur web. */
    static class PrintDatasourceUrl {

        public static void main(String[] args) {
            try (var context = new SpringApplicationBuilder(PrintDatasourceUrl.class)
                    .web(WebApplicationType.NONE)
                    .run(args)) {
                System.out.println(RESULT + context.getEnvironment().getProperty("spring.datasource.url"));
            }
        }
    }
}
