package app.wherely.engine.exceptions;

import static org.assertj.core.api.Assertions.assertThat;

import app.wherely.engine.config.SecurityConfig;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.sql.SQLException;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.BadSqlGrammarException;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.web.servlet.assertj.MockMvcTester;
import org.springframework.test.web.servlet.assertj.MvcTestResult;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

/** Chaque erreur de l'API est renvoyée en Problem Details, sans détail interne (WHR-136). */
@WebMvcTest(controllers = GlobalExceptionHandlerTests.FailingController.class)
@Import({GlobalExceptionHandlerTests.FailingController.class, SecurityConfig.class})
@ExtendWith(OutputCaptureExtension.class)
@WithMockUser
class GlobalExceptionHandlerTests {

    private static final String MESSAGE_HEADER = "X-Test-Message";
    private static final String INTERNAL_MESSAGE = "voyage 42 de Camille";
    private static final String SQL = "select secret_column from hidden_table";

    @Autowired
    private MockMvcTester mockMvc;

    @Test
    void invalidFieldsReturn400WithEveryRejectedField() {
        var result = postPayload("""
                {"name": " ", "description": "trop long"}
                """);

        assertProblem(result, 400, "validation_failed");
        assertThat(result)
                .bodyJson()
                .extractingPath("$.errors")
                .asArray()
                .containsExactlyInAnyOrder(
                        Map.of("field", "name", "code", "not_blank"), Map.of("field", "description", "code", "size"));
    }

    @Test
    void validFieldIsNotListedAmongRejectedFields() {
        var result = postPayload("""
                {"name": "Japon", "description": "trop long"}
                """);

        assertProblem(result, 400, "validation_failed");
        assertThat(result)
                .bodyJson()
                .extractingPath("$.errors")
                .asArray()
                .containsExactly(Map.of("field", "description", "code", "size"));
    }

    @Test
    void unreadableJsonReturns400() {
        var result = postPayload("{\"name\": ");

        assertProblem(result, 400, "malformed_request");
        assertNoErrorsField(result);
    }

    @Test
    void forbiddenAccessReturns403WithoutExceptionMessage() {
        var result = getWithMessage("/test-errors/forbidden", INTERNAL_MESSAGE);

        assertProblem(result, 403, "forbidden");
        assertNoErrorsField(result);
        assertThat(result).bodyText().doesNotContain(INTERNAL_MESSAGE);
    }

    @Test
    void missingResourceReturns404WithoutExceptionMessage() {
        var result = getWithMessage("/test-errors/not-found", INTERNAL_MESSAGE);

        assertProblem(result, 404, "not_found");
        assertNoErrorsField(result);
        assertThat(result).bodyText().doesNotContain(INTERNAL_MESSAGE);
    }

    @Test
    void missingResourcesAreIndistinguishableOnSameUrl() throws Exception {
        var absent = getWithMessage("/test-errors/not-found", "voyage absent");
        var hidden = getWithMessage("/test-errors/not-found", "appelant non membre du voyage");

        // Sans ces vérifications, deux réponses vides seraient aussi identiques
        assertProblem(absent, 404, "not_found");
        assertProblem(hidden, 404, "not_found");
        assertThat(hidden.getResponse().getContentAsString())
                .isEqualTo(absent.getResponse().getContentAsString());
    }

    @Test
    void unknownRouteReturns404() {
        var result = mockMvc.get().uri("/test-errors/unknown-route").exchange();

        assertProblem(result, 404, "not_found");
        assertNoErrorsField(result);
    }

    @Test
    void conflictReturns409WithoutExceptionMessage() {
        var result = getWithMessage("/test-errors/conflict", INTERNAL_MESSAGE);

        assertProblem(result, 409, "conflict");
        assertNoErrorsField(result);
        assertThat(result).bodyText().doesNotContain(INTERNAL_MESSAGE);
    }

    @Test
    void unexpectedExceptionReturns500WithoutInternalDetails() {
        var result = mockMvc.get().uri("/test-errors/unexpected").exchange();

        assertProblem(result, 500, "internal_error");
        assertNoErrorsField(result);
        assertThat(result)
                .bodyText()
                .doesNotContain(INTERNAL_MESSAGE, SQL, "hidden_table")
                .doesNotContain("Exception", "org.springframework", "java.sql", "app.wherely")
                .doesNotContain(".java:");
    }

    @Test
    void unexpectedExceptionIsLoggedWithStackTrace(CapturedOutput output) {
        var result = mockMvc.get().uri("/test-errors/unexpected").exchange();

        assertThat(result).hasStatus(500);
        assertThat(output)
                .contains(BadSqlGrammarException.class.getName())
                .contains(SQL)
                .contains("at " + FailingController.class.getName() + ".unexpected(");
    }

    private MvcTestResult postPayload(String json) {
        return mockMvc.post()
                .uri("/test-errors/validation")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .exchange();
    }

    private MvcTestResult getWithMessage(String uri, String message) {
        return mockMvc.get().uri(uri).header(MESSAGE_HEADER, message).exchange();
    }

    /** Format commun à toutes les erreurs. Le texte de title et de detail n'est pas spécifié. */
    private static void assertProblem(MvcTestResult result, int status, String code) {
        assertThat(result).hasStatus(status).hasContentType(MediaType.APPLICATION_PROBLEM_JSON);
        assertThat(result).bodyJson().extractingPath("$.code").isEqualTo(code);
        assertThat(result).bodyJson().extractingPath("$.status").isEqualTo(status);
        for (var field : new String[] {"type", "title", "detail", "instance"}) {
            assertThat(result)
                    .bodyJson()
                    .extractingPath("$." + field)
                    .asString()
                    .isNotBlank();
        }
    }

    private static void assertNoErrorsField(MvcTestResult result) {
        assertThat(result).bodyJson().doesNotHavePath("$.errors");
    }

    /** Imbriqué dans une classe de test : ignoré par la détection des composants, d'où l'import explicite. */
    @RestController
    static class FailingController {

        @PostMapping("/test-errors/validation")
        void validation(@Valid @RequestBody TestPayload payload) {}

        @GetMapping("/test-errors/forbidden")
        void forbidden(@RequestHeader(MESSAGE_HEADER) String message) {
            throw new AccessForbiddenException(message);
        }

        @GetMapping("/test-errors/not-found")
        void notFound(@RequestHeader(MESSAGE_HEADER) String message) {
            throw new ResourceNotFoundException(message);
        }

        @GetMapping("/test-errors/conflict")
        void conflict(@RequestHeader(MESSAGE_HEADER) String message) {
            throw new ConflictException(message);
        }

        @GetMapping("/test-errors/unexpected")
        void unexpected() {
            throw new BadSqlGrammarException("lecture", SQL, new SQLException(INTERNAL_MESSAGE));
        }
    }

    record TestPayload(@NotBlank String name, @Size(max = 5) String description) {}
}
