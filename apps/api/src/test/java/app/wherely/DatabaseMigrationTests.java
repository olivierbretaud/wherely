package app.wherely;

import static org.assertj.core.api.Assertions.assertThat;

import liquibase.integration.spring.SpringLiquibase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;

/** Les changesets sont appliqués à une base vide au démarrage du contexte. */
@SpringBootTest
@Import(PostgresTestConfiguration.class)
class DatabaseMigrationTests {

    @Autowired
    private JdbcClient jdbcClient;

    @Autowired
    private SpringLiquibase liquibase;

    @Test
    void refLocaleContainsSupportedLanguagesInDisplayOrder() {
        var codes = jdbcClient
                .sql("select code from ref_locale where is_active order by sort_order")
                .query(String.class)
                .list();

        assertThat(codes).containsExactly("fr", "en");
    }

    @Test
    void secondRunAppliesNothing() throws Exception {
        var before = appliedChangesets();

        liquibase.afterPropertiesSet();

        assertThat(before).isPositive();
        assertThat(appliedChangesets()).isEqualTo(before);
    }

    private long appliedChangesets() {
        return jdbcClient
                .sql("select count(*) from databasechangelog")
                .query(Long.class)
                .single();
    }
}
