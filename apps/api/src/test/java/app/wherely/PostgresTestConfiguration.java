package app.wherely;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.context.annotation.Bean;
import org.testcontainers.postgresql.PostgreSQLContainer;

/** Base PostgreSQL jetable : à importer dans chaque test qui démarre le contexte Spring avec une base. */
@TestConfiguration(proxyBeanMethods = false)
public class PostgresTestConfiguration {

    // Même version que infra/docker-compose.dev.yml
    private static final String IMAGE = "postgres:16.16";

    @Bean
    @ServiceConnection
    PostgreSQLContainer postgres() {
        return new PostgreSQLContainer(IMAGE);
    }
}
