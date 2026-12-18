package app.wherely;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.test.web.servlet.assertj.MockMvcTester;
import org.springframework.test.web.servlet.assertj.MvcTestResult;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Routes fermées par défaut, CORS et en-têtes de sécurité, avec les réglages habituels (WHR-137). Le vrai serveur
 * sert aux comportements de Tomcat, que MockMvc ne voit pas.
 */
@ExtendWith(OutputCaptureExtension.class)
// Origine fixée : APP_URL peut être changée dans le .env du poste
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = "APP_URL=" + SecurityTests.FRONT_ORIGIN)
@AutoConfigureMockMvc
@Import({PostgresTestConfiguration.class, SecurityTests.ProtectedController.class})
class SecurityTests {

    private static final String HEALTH = "/actuator/health";
    private static final String PROTECTED = "/test-security/protected";
    private static final String UNKNOWN = "/test-security/unknown-route";
    static final String FRONT_ORIGIN = "http://localhost:5173";
    private static final String INTERNAL_MESSAGE = "voyage 42 de Camille";
    private static final String HSTS = "Strict-Transport-Security";
    private static final long ONE_YEAR_IN_SECONDS = 31_536_000;

    @Autowired
    private MockMvcTester mockMvc;

    @Autowired
    private ApplicationContext context;

    @LocalServerPort
    private int port;

    // --- Routes fermées par défaut ---

    @Test
    void healthIsPublic() {
        assertThat(get(HEALTH)).hasStatus(200);
    }

    @ParameterizedTest
    @ValueSource(strings = {PROTECTED, UNKNOWN, "/error", "/login", "/logout"})
    void anonymousCannotTellWhichRoutesExist(String path) {
        assertUnauthorized(get(path), path);
    }

    @ParameterizedTest
    @ValueSource(strings = {PROTECTED, UNKNOWN})
    void anonymousPostReturns401AndNotACsrfError(String path) {
        assertUnauthorized(mockMvc.post().uri(path).exchange(), path);
    }

    @Test
    void unauthorizedResponseHasNoInternalDetails() {
        var result = get(PROTECTED);

        assertUnauthorized(result, PROTECTED);
        assertThat(result)
                .bodyText()
                .doesNotContain("Exception", "org.springframework", "app.wherely", ".java:")
                .doesNotContain("Full authentication is required");
    }

    @Test
    void browserIsNeitherRedirectedNorAskedForAPassword() {
        var result = mockMvc.get().uri(PROTECTED).accept(MediaType.TEXT_HTML).exchange();

        assertUnauthorized(result, PROTECTED);
        assertThat(header(result, HttpHeaders.LOCATION)).isNull();
        assertNoBasicChallenge(result);
    }

    /** Tomcat accepte dans un chemin des caractères que java.net.URI refuse ; MockMvc les encoderait. */
    @Test
    void anonymousOnAPathThatIsNotAValidUriGets401() {
        var result = mockMvc.get()
                .uri("/inconnu")
                .with(request -> {
                    request.setRequestURI("/inconnu[1]");
                    return request;
                })
                .exchange();

        assertThat(result).hasStatus(401).hasContentType(MediaType.APPLICATION_PROBLEM_JSON);
        assertThat(result).bodyJson().extractingPath("$.code").isEqualTo("unauthorized");
    }

    @ParameterizedTest
    @ValueSource(strings = {"illisible", "application/pdf"})
    void refusalKeepsItsFormatWhateverTheAcceptHeader(String accept) {
        var result =
                mockMvc.get().uri(PROTECTED).header(HttpHeaders.ACCEPT, accept).exchange();

        assertUnauthorized(result, PROTECTED);
    }

    // --- Requête refusée par le pare-feu HTTP de Spring Security ---

    @ParameterizedTest
    @ValueSource(strings = {"/test-security//protected", "/test-security/protected;a=1"})
    void suspiciousPathReturns400WithoutTheReason(String path) {
        var result = mockMvc.get()
                .uri(PROTECTED)
                .with(request -> {
                    request.setRequestURI(path);
                    return request;
                })
                .exchange();

        assertProblem(result, 400, "malformed_request", path);
        assertThat(result).bodyText().doesNotContain("potentially malicious", "rejected");
    }

    @Test
    void refusedHeaderIsNeitherReturnedNorLogged(CapturedOutput output) {
        var result = mockMvc.get()
                .uri(PROTECTED)
                .header(HttpHeaders.ORIGIN, "secret-de-camille\u0001")
                .exchange();

        assertProblem(result, 400, "malformed_request", PROTECTED);
        assertThat(result).bodyText().doesNotContain("secret-de-camille");
        assertThat(output).doesNotContain("secret-de-camille");
    }

    // --- Utilisateur authentifié ---

    @Test
    void authenticatedUserReachesAnExistingRoute() {
        assertThat(getAuthenticated(PROTECTED)).hasStatus(200);
    }

    @Test
    void accessDeniedExceptionReturns403WithoutItsMessage() {
        var path = "/test-security/access-denied";
        var result = getAuthenticated(path);

        assertProblem(result, 403, "forbidden", path);
        assertThat(result).bodyText().doesNotContain(INTERNAL_MESSAGE);
    }

    @Test
    void authenticationExceptionReturns401WithoutItsMessage() {
        var path = "/test-security/authentication-failure";
        var result = getAuthenticated(path);

        assertUnauthorized(result, path);
        assertThat(result).bodyText().doesNotContain(INTERNAL_MESSAGE);
    }

    @Test
    void authenticatedUserOnAnUnknownRouteGets404() {
        assertProblem(getAuthenticated(UNKNOWN), 404, "not_found", UNKNOWN);
    }

    // --- Aucune session ---

    @ParameterizedTest
    @ValueSource(strings = {HEALTH, PROTECTED, UNKNOWN})
    void anonymousRequestCreatesNeitherSessionNorCookie(String path) {
        assertNoSession(get(path));
    }

    @ParameterizedTest
    @ValueSource(
            strings = {PROTECTED, "/test-security/access-denied", "/test-security/authentication-failure", UNKNOWN})
    void authenticatedRequestCreatesNeitherSessionNorCookie(String path) {
        assertNoSession(getAuthenticated(path));
    }

    // --- CORS ---

    @ParameterizedTest
    @ValueSource(strings = {"GET", "POST", "PUT", "PATCH", "DELETE"})
    void preflightFromTheFrontIsAcceptedWithoutAuthentication(String method) {
        var result = preflight(mockMvc, FRONT_ORIGIN, method);

        assertThat(result).hasStatus2xxSuccessful();
        assertThat(header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_ORIGIN)).isEqualTo(FRONT_ORIGIN);
        assertThat(header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_METHODS)).contains(method);
        assertThat(header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_HEADERS))
                .containsIgnoringCase("authorization")
                .containsIgnoringCase("content-type");
    }

    @ParameterizedTest
    @ValueSource(
            strings = {
                "https://pirate.example",
                "https://localhost:5173",
                "http://localhost:5174",
                "http://localhost:5173.pirate.example"
            })
    void preflightFromAnotherOriginIsRefused(String origin) {
        var result = preflight(mockMvc, origin, "GET");

        assertThat(result).hasStatus(403);
        assertThat(header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_ORIGIN)).isNull();
    }

    @Test
    void frontCanReadAnUnauthorizedResponse() {
        var result = mockMvc.get()
                .uri(PROTECTED)
                .header(HttpHeaders.ORIGIN, FRONT_ORIGIN)
                .exchange();

        assertUnauthorized(result, PROTECTED);
        assertThat(header(result, HttpHeaders.ACCESS_CONTROL_ALLOW_ORIGIN)).isEqualTo(FRONT_ORIGIN);
    }

    // --- En-têtes de sécurité, sur une réponse 200 et sur une réponse 401 ---

    @ParameterizedTest
    @ValueSource(strings = {HEALTH, PROTECTED})
    void contentSecurityPolicyForbidsEverything(String path) {
        assertThat(header(get(path), "Content-Security-Policy"))
                .contains("default-src 'none'")
                .contains("frame-ancestors 'none'");
    }

    @ParameterizedTest
    @ValueSource(strings = {HEALTH, PROTECTED})
    void contentTypeIsNotGuessed(String path) {
        assertThat(header(get(path), "X-Content-Type-Options")).isEqualTo("nosniff");
    }

    @ParameterizedTest
    @ValueSource(strings = {HEALTH, PROTECTED})
    void referrerIsLimitedToTheOrigin(String path) {
        assertThat(header(get(path), "Referrer-Policy")).isEqualTo("strict-origin-when-cross-origin");
    }

    @ParameterizedTest
    @ValueSource(strings = {HEALTH, PROTECTED})
    void httpsResponseImposesHttpsForAYear(String path) {
        var result = mockMvc.get().uri(path).secure(true).exchange();

        assertImposesHttps(header(result, HSTS));
    }

    @Test
    void httpsSeenByTheProxyImposesHttpsForAYear() throws Exception {
        var response = send(request(HEALTH).header("X-Forwarded-Proto", "https"));

        assertThat(response.statusCode()).isEqualTo(200);
        assertImposesHttps(response.headers().firstValue(HSTS).orElse(null));
    }

    @Test
    void httpResponseDoesNotImposeHttps() throws Exception {
        var response = send(request(HEALTH));

        assertThat(response.statusCode()).isEqualTo(200);
        assertThat(response.headers().firstValue(HSTS)).isEmpty();
    }

    // --- Aucun utilisateur par défaut ---

    @Test
    void noDefaultUserExists() {
        assertThat(context.getBeanNamesForType(UserDetailsService.class)).isEmpty();
    }

    /** Aucune autre classe n'a ce contexte Spring : il démarre donc toujours pendant la capture de cette classe. */
    @Test
    void noPasswordIsGeneratedAtStartup(CapturedOutput output) {
        // Sans cette vérification, une capture commencée après le démarrage ferait passer le test
        assertThat(output).contains("Started " + SecurityTests.class.getSimpleName());
        assertThat(output).doesNotContain("Using generated security password");
    }

    static MvcTestResult preflight(MockMvcTester mockMvc, String origin, String method) {
        return mockMvc.options()
                .uri(PROTECTED)
                .header(HttpHeaders.ORIGIN, origin)
                .header(HttpHeaders.ACCESS_CONTROL_REQUEST_METHOD, method)
                .header(HttpHeaders.ACCESS_CONTROL_REQUEST_HEADERS, "authorization, content-type")
                .exchange();
    }

    static String header(MvcTestResult result, String name) {
        return result.getResponse().getHeader(name);
    }

    private MvcTestResult get(String path) {
        return mockMvc.get().uri(path).exchange();
    }

    private MvcTestResult getAuthenticated(String path) {
        return mockMvc.get().uri(path).with(user("camille")).exchange();
    }

    private HttpRequest.Builder request(String path) {
        return HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path))
                .timeout(Duration.ofSeconds(30));
    }

    private static HttpResponse<String> send(HttpRequest.Builder request) throws IOException, InterruptedException {
        try (var client = HttpClient.newHttpClient()) {
            return client.send(request.build(), HttpResponse.BodyHandlers.ofString());
        }
    }

    private static void assertUnauthorized(MvcTestResult result, String path) {
        assertProblem(result, 401, "unauthorized", path);
        assertNoBasicChallenge(result);
    }

    /** Le texte de title et de detail n'est pas spécifié. */
    private static void assertProblem(MvcTestResult result, int status, String code, String path) {
        assertThat(result).hasStatus(status).hasContentType(MediaType.APPLICATION_PROBLEM_JSON);
        assertThat(result).bodyJson().extractingPath("$.type").isEqualTo("about:blank");
        assertThat(result).bodyJson().extractingPath("$.title").asString().isNotBlank();
        assertThat(result).bodyJson().extractingPath("$.status").isEqualTo(status);
        assertThat(result).bodyJson().extractingPath("$.detail").asString().isNotBlank();
        assertThat(result).bodyJson().extractingPath("$.instance").isEqualTo(path);
        assertThat(result).bodyJson().extractingPath("$.code").isEqualTo(code);
    }

    /** Avec Basic, le navigateur ouvrirait sa propre fenêtre de connexion. */
    private static void assertNoBasicChallenge(MvcTestResult result) {
        assertThat(result.getResponse().getHeaders(HttpHeaders.WWW_AUTHENTICATE))
                .noneMatch(challenge -> challenge.regionMatches(true, 0, "Basic", 0, 5));
    }

    private static void assertNoSession(MvcTestResult result) {
        assertThat(result.getRequest().getSession(false)).isNull();
        assertThat(result.getResponse().getCookies()).isEmpty();
        assertThat(header(result, HttpHeaders.SET_COOKIE)).isNull();
    }

    private static void assertImposesHttps(String header) {
        assertThat(header).isNotNull().containsIgnoringCase("includeSubDomains");
        var maxAge = Pattern.compile("max-age=(\\d+)").matcher(header);
        assertThat(maxAge.find()).isTrue();
        assertThat(Long.parseLong(maxAge.group(1))).isGreaterThanOrEqualTo(ONE_YEAR_IN_SECONDS);
    }

    /** Imbriqué dans une classe de test : ignoré par la détection des composants, d'où l'import explicite. */
    @RestController
    static class ProtectedController {

        @GetMapping(PROTECTED)
        void read() {}

        @PostMapping(PROTECTED)
        void write() {}

        @GetMapping("/test-security/access-denied")
        void accessDenied() {
            throw new AccessDeniedException(INTERNAL_MESSAGE);
        }

        @GetMapping("/test-security/authentication-failure")
        void authenticationFailure() {
            throw new BadCredentialsException(INTERNAL_MESSAGE);
        }
    }
}
