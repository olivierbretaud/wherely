package app.wherely.engine.config;

import static org.assertj.core.api.Assertions.assertThat;

import app.wherely.engine.exceptions.ErrorCode;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.Operation;
import io.swagger.v3.oas.models.PathItem;
import io.swagger.v3.oas.models.Paths;
import io.swagger.v3.oas.models.media.Schema;
import io.swagger.v3.oas.models.responses.ApiResponse;
import io.swagger.v3.oas.models.responses.ApiResponses;
import java.util.Arrays;
import org.junit.jupiter.api.Test;

/** Le contrat annonce le format d'erreur de l'API (WHR-136). */
class OpenApiConfigTests {

    private final OpenApiConfig config = new OpenApiConfig();

    @Test
    void contractListsEveryErrorCode() {
        Schema<?> problem = config.openApi().getComponents().getSchemas().get("Problem");
        Schema<?> code = problem.getProperties().get("code");

        assertThat(code.getEnum())
                .map(Object::toString)
                .containsExactlyElementsOf(
                        Arrays.stream(ErrorCode.values()).map(ErrorCode::code).toList());
    }

    @Test
    void everyOperationAnnouncesTheErrorFormat() {
        var get = new Operation().responses(new ApiResponses().addApiResponse("200", new ApiResponse()));
        var post = new Operation();
        var contract = new OpenAPI()
                .paths(new Paths()
                        .addPathItem("/travels", new PathItem().get(get).post(post)));

        config.problemResponse().customise(contract);

        assertThat(get.getResponses()).containsOnlyKeys("200", "default");
        assertThat(get.getResponses().get("default").get$ref()).isEqualTo("#/components/responses/Problem");
        assertThat(post.getResponses()).containsOnlyKeys("default");
    }

    @Test
    void contractWithoutEndpointIsLeftAsIs() {
        var contract = new OpenAPI();

        config.problemResponse().customise(contract);

        assertThat(contract.getPaths()).isNull();
    }
}
