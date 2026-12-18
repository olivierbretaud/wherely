package app.wherely;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.assertj.MockMvcTester;

/**
 * Sécurité quand la configuration change (WHR-137) : autre adresse du front, et contrat OpenAPI activé comme par
 * generateOpenApiDocs. Les deux réglages sont indépendants : un seul contexte Spring suffit.
 */
@SpringBootTest(properties = {"APP_URL=https://carnet.example", "springdoc.api-docs.enabled=true"})
@AutoConfigureMockMvc
@Import({PostgresTestConfiguration.class, SecurityTests.ProtectedController.class})
class SecurityCustomSettingsTests {

    @Autowired
    private MockMvcTester mockMvc;

    @Test
    void preflightFromTheConfiguredOriginIsAccepted() {
        var result = SecurityTests.preflight(mockMvc, "https://carnet.example", "GET");

        assertThat(result).hasStatus2xxSuccessful();
        assertThat(SecurityTests.header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_ORIGIN))
                .isEqualTo("https://carnet.example");
    }

    @Test
    void defaultOriginIsRefusedWhenAnotherOneIsConfigured() {
        var result = SecurityTests.preflight(mockMvc, "http://localhost:5173", "GET");

        assertThat(result).hasStatus(403);
        assertThat(SecurityTests.header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_ORIGIN))
                .isNull();
    }

    @Test
    void enabledOpenApiDocsArePublic() {
        var result = mockMvc.get().uri("/v3/api-docs").exchange();

        assertThat(result).hasStatus(200);
        assertThat(result).bodyJson().hasPath("$.openapi");
    }

    @ParameterizedTest
    @ValueSource(strings = {"/test-security/protected", "/test-security/unknown-route"})
    void otherRoutesStayClosedWhenOpenApiDocsAreEnabled(String path) {
        var result = mockMvc.get().uri(path).exchange();

        assertThat(result).hasStatus(401).hasContentType(MediaType.APPLICATION_PROBLEM_JSON);
        assertThat(result).bodyJson().extractingPath("$.code").isEqualTo("unauthorized");
    }
}
