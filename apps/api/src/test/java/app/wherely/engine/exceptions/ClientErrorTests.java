package app.wherely.engine.exceptions;

import static org.assertj.core.api.Assertions.assertThat;

import app.wherely.engine.config.SecurityConfig;
import jakarta.validation.Constraint;
import jakarta.validation.ConstraintValidator;
import jakarta.validation.ConstraintValidatorContext;
import jakarta.validation.Payload;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.web.servlet.assertj.MockMvcTester;
import org.springframework.test.web.servlet.assertj.MvcTestResult;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/** Une requête mal formée est une erreur de l'appelant (4xx), jamais une panne de l'API (WHR-136). */
@WebMvcTest(controllers = ClientErrorTests.StrictController.class)
@Import({ClientErrorTests.StrictController.class, SecurityConfig.class})
@WithMockUser
class ClientErrorTests {

    @Autowired
    private MockMvcTester mockMvc;

    @Test
    void wrongMethodReturns405() {
        var result = mockMvc.delete().uri("/test-client-errors/search?page=1").exchange();

        assertProblem(result, 405, "method_not_allowed");
        assertThat(result).headers().containsHeader("Allow");
    }

    @Test
    void unavailableResponseFormatReturns406() {
        var result = mockMvc.get()
                .uri("/test-client-errors/search?page=1")
                .accept(MediaType.APPLICATION_PDF)
                .exchange();

        assertProblem(result, 406, "not_acceptable");
    }

    @Test
    void unsupportedRequestFormatReturns415() {
        var result = mockMvc.post()
                .uri("/test-client-errors/body")
                .contentType(MediaType.TEXT_PLAIN)
                .content("texte")
                .exchange();

        assertProblem(result, 415, "unsupported_media_type");
    }

    @ParameterizedTest
    @ValueSource(strings = {"", "[]", "{\"items\": \"texte\"}"})
    void emptyOrWronglyTypedBodyReturns400(String body) {
        assertProblem(postBody(body), 400, "malformed_request");
    }

    @ParameterizedTest
    @ValueSource(strings = {"", "?page=abc"})
    void missingOrWronglyTypedParameterReturns400(String query) {
        var result = mockMvc.get().uri("/test-client-errors/search" + query).exchange();

        assertProblem(result, 400, "malformed_request");
    }

    @Test
    void rejectedParameterIsListedLikeAField() {
        var result = mockMvc.get().uri("/test-client-errors/search?page=0").exchange();

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "page", "code", "min"));
    }

    @Test
    void nestedFieldsAreListedWithTheirPath() {
        var result = postBody("{\"items\": [{\"name\": \"a\"}, {\"name\": \" \"}]}");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "items[1].name", "code", "not_blank"));
    }

    @Test
    void everyBrokenRuleOfAFieldIsListed() {
        var result = postBody("{\"items\": [], \"code\": \"ABCDEF\"}");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "code", "code", "size"), Map.of("field", "code", "code", "pattern"));
    }

    /** Tomcat accepte dans un chemin des caractères que java.net.URI refuse ; MockMvc les encoderait. */
    @ParameterizedTest
    @CsvSource({
        "/inconnu[1], 404, not_found",
        // Refusé par le pare-feu HTTP de Spring Security, avant la recherche de la route (WHR-137)
        "//, 400, malformed_request"
    })
    void pathThatIsNotAValidUriKeepsTheFormat(String path, int status, String code) {
        var unknownRoute = mockMvc.get()
                .uri("/inconnu")
                .with(request -> {
                    request.setRequestURI(path);
                    return request;
                })
                .exchange();

        assertProblem(unknownRoute, status, code);
        assertInstance(unknownRoute, "about:blank");
    }

    @Test
    void instanceIsTheRequestedPath() {
        var unknownRoute = mockMvc.get().uri("/inconnu/a b?page=1").exchange();
        var businessError = mockMvc.get().uri("/test-client-errors/missing/abc").exchange();

        assertInstance(unknownRoute, "/inconnu/a%20b");
        assertInstance(businessError, "/test-client-errors/missing/abc");
    }

    @Test
    void businessErrorOnAPathThatIsNotAValidUriKeepsItsStatus() {
        var result = mockMvc.get()
                .uri("/test-client-errors/missing/{token}", "a[1]")
                .with(request -> {
                    request.setRequestURI("/test-client-errors/missing/a[1]");
                    return request;
                })
                .exchange();

        assertProblem(result, 404, "not_found");
    }

    @Test
    void invalidReturnValueIsAnInternalErrorWithoutDetails() {
        var result = mockMvc.get().uri("/test-client-errors/broken-result").exchange();

        assertProblem(result, 500, "internal_error");
        assertThat(result).bodyJson().doesNotHavePath("$.errors");
    }

    @Test
    void elementsOfAListBodyAreListedWithTheirIndex() {
        var result = post("/test-client-errors/list", "[{\"name\": \" \"}, {\"name\": \"a\"}, {\"name\": \"\"}]");

        assertProblem(result, 400, "validation_failed");
        assertErrors(
                result,
                Map.of("field", "[0].name", "code", "not_blank"),
                Map.of("field", "[2].name", "code", "not_blank"));
    }

    @Test
    void ruleOnTheWholeObjectHasNoField() {
        var result = post("/test-client-errors/period", "{\"start\": 2, \"end\": 1}");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("code", "ordered_period"));
    }

    @Test
    void ruleOnAWholeListElementKeepsItsIndex() {
        var result = post("/test-client-errors/periods", "[{\"start\": 1, \"end\": 2}, {\"start\": 2, \"end\": 1}]");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "[1]", "code", "ordered_period"));
    }

    @Test
    void parameterAndBodyAreRejectedTogether() {
        var result = post("/test-client-errors/parameter-and-body?page=0", "{\"name\": \" \"}");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "page", "code", "min"), Map.of("field", "name", "code", "not_blank"));
    }

    @Test
    void ruleOnAWholeListBodyHasNoField() {
        var result = post("/test-client-errors/names", "[]");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("code", "not_empty"));
    }

    @Test
    void simpleElementsOfAListBodyAreListedByTheirIndexAlone() {
        var result = post("/test-client-errors/names", "[\"a\", \" \"]");

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "[1]", "code", "not_blank"));
    }

    @Test
    void wronglyTypedParameterInAnObjectReturns400LikeASimpleOne() {
        var result =
                mockMvc.get().uri("/test-client-errors/filter?page=abc&size=0").exchange();

        assertProblem(result, 400, "malformed_request");
        assertThat(result).bodyJson().doesNotHavePath("$.errors");
    }

    @Test
    void rejectedParameterInAnObjectIsListedLikeAField() {
        var result =
                mockMvc.get().uri("/test-client-errors/filter?page=1&size=0").exchange();

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "size", "code", "min"));
    }

    @Test
    void elementsOfAListParameterAreListedWithTheirIndex() {
        var result = mockMvc.get()
                .uri("/test-client-errors/tags")
                .param("tags", "a", " ")
                .exchange();

        assertProblem(result, 400, "validation_failed");
        assertErrors(result, Map.of("field", "tags[1]", "code", "not_blank"));
    }

    @Test
    void clientErrorWithoutItsOwnCodeKeepsItsStatus() {
        var result = mockMvc.get().uri("/test-client-errors/too-many").exchange();

        assertProblem(result, 429, "malformed_request");
    }

    private MvcTestResult postBody(String json) {
        return post("/test-client-errors/body", json);
    }

    private MvcTestResult post(String uri, String json) {
        return mockMvc.post()
                .uri(uri)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .exchange();
    }

    private static void assertProblem(MvcTestResult result, int status, String code) {
        assertThat(result).hasStatus(status).hasContentType(MediaType.APPLICATION_PROBLEM_JSON);
        assertThat(result).bodyJson().extractingPath("$.code").isEqualTo(code);
    }

    private static void assertInstance(MvcTestResult result, String instance) {
        assertThat(result).bodyJson().extractingPath("$.instance").isEqualTo(instance);
    }

    private static void assertErrors(MvcTestResult result, Object... errors) {
        assertThat(result).bodyJson().extractingPath("$.errors").asArray().containsExactlyInAnyOrder(errors);
    }

    /** Imbriqué dans une classe de test : ignoré par la détection des composants, d'où l'import explicite. */
    @RestController
    static class StrictController {

        @GetMapping(path = "/test-client-errors/search", produces = MediaType.APPLICATION_JSON_VALUE)
        String search(@RequestParam @Min(1) int page) {
            return "{}";
        }

        @PostMapping(path = "/test-client-errors/body", consumes = MediaType.APPLICATION_JSON_VALUE)
        void body(@Valid @RequestBody TestPayload payload) {}

        @PostMapping(path = "/test-client-errors/list", consumes = MediaType.APPLICATION_JSON_VALUE)
        void list(@Valid @RequestBody List<TestItem> items) {}

        @PostMapping(path = "/test-client-errors/period", consumes = MediaType.APPLICATION_JSON_VALUE)
        void period(@Valid @RequestBody TestPeriod period) {}

        @PostMapping(path = "/test-client-errors/periods", consumes = MediaType.APPLICATION_JSON_VALUE)
        void periods(@Valid @RequestBody List<TestPeriod> periods) {}

        @PostMapping(path = "/test-client-errors/parameter-and-body", consumes = MediaType.APPLICATION_JSON_VALUE)
        void parameterAndBody(@RequestParam @Min(1) int page, @Valid @RequestBody TestItem item) {}

        @PostMapping(path = "/test-client-errors/names", consumes = MediaType.APPLICATION_JSON_VALUE)
        void names(@RequestBody @NotEmpty List<@NotBlank String> names) {}

        @GetMapping("/test-client-errors/filter")
        void filter(@Valid TestFilter filter) {}

        @GetMapping("/test-client-errors/tags")
        void tags(@RequestParam List<@NotBlank String> tags) {}

        @GetMapping("/test-client-errors/missing/{token}")
        void missing(@PathVariable String token) {
            throw new ResourceNotFoundException("Absent");
        }

        @GetMapping("/test-client-errors/broken-result")
        @NotBlank
        String brokenResult() {
            return " ";
        }

        @GetMapping("/test-client-errors/too-many")
        void tooMany() {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS);
        }
    }

    record TestPayload(
            List<@Valid TestItem> items,
            @Size(max = 5) @Pattern(regexp = "[a-z]*") String code) {}

    record TestItem(@NotBlank String name) {}

    record TestFilter(int page, @Min(1) int size) {}

    @OrderedPeriod
    record TestPeriod(int start, int end) {}

    @Target(ElementType.TYPE)
    @Retention(RetentionPolicy.RUNTIME)
    @Constraint(validatedBy = OrderedPeriodValidator.class)
    @interface OrderedPeriod {
        String message() default "";

        Class<?>[] groups() default {};

        Class<? extends Payload>[] payload() default {};
    }

    static class OrderedPeriodValidator implements ConstraintValidator<OrderedPeriod, TestPeriod> {

        @Override
        public boolean isValid(TestPeriod period, ConstraintValidatorContext context) {
            return period.start() <= period.end();
        }
    }
}
