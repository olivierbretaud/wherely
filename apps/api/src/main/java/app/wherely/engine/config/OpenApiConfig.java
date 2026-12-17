package app.wherely.engine.config;

import app.wherely.engine.exceptions.ErrorCode;
import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.Operation;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.media.ArraySchema;
import io.swagger.v3.oas.models.media.Content;
import io.swagger.v3.oas.models.media.IntegerSchema;
import io.swagger.v3.oas.models.media.MediaType;
import io.swagger.v3.oas.models.media.ObjectSchema;
import io.swagger.v3.oas.models.media.Schema;
import io.swagger.v3.oas.models.media.StringSchema;
import io.swagger.v3.oas.models.responses.ApiResponse;
import io.swagger.v3.oas.models.responses.ApiResponses;
import io.swagger.v3.oas.models.servers.Server;
import java.util.Arrays;
import java.util.List;
import org.springdoc.core.customizers.OpenApiCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** En-tête du contrat OpenAPI et format d'erreur commun : valeurs fixes, indépendantes de l'environnement. */
@Configuration
public class OpenApiConfig {

    private static final String PROBLEM = "Problem";

    @Bean
    OpenAPI openApi() {
        return new OpenAPI()
                .info(new Info().title("API").version("1"))
                .servers(List.of(new Server().url("/")))
                .components(new Components()
                        .addSchemas(PROBLEM, problemSchema())
                        .addResponses(
                                PROBLEM,
                                new ApiResponse()
                                        .description("Erreur, au format Problem Details")
                                        .content(new Content()
                                                .addMediaType(
                                                        "application/problem+json",
                                                        new MediaType()
                                                                .schema(new Schema<>()
                                                                        .$ref("#/components/schemas/" + PROBLEM))))));
    }

    /** Chaque endpoint annonce le format d'erreur, sans avoir à le déclarer. */
    @Bean
    OpenApiCustomizer problemResponse() {
        return contract -> {
            if (contract.getPaths() != null) {
                contract.getPaths().values().stream()
                        .flatMap(path -> path.readOperations().stream())
                        .forEach(OpenApiConfig::addProblemResponse);
            }
        };
    }

    private static void addProblemResponse(Operation operation) {
        if (operation.getResponses() == null) {
            operation.setResponses(new ApiResponses());
        }
        operation.getResponses().addApiResponse("default", new ApiResponse().$ref("#/components/responses/" + PROBLEM));
    }

    private static Schema<?> problemSchema() {
        Schema<?> violation = new ObjectSchema()
                .addProperty(
                        "field",
                        new StringSchema()
                                .description(
                                        "Champ refusé, par exemple items[0].name ; absent si la règle porte sur l'objet entier"))
                .addProperty("code", new StringSchema().description("Règle non respectée, par exemple not_blank"));
        violation.setRequired(List.of("code"));
        Schema<?> problem = new ObjectSchema()
                .addProperty("type", new StringSchema())
                .addProperty("title", new StringSchema())
                .addProperty("status", new IntegerSchema())
                .addProperty("detail", new StringSchema().description("Texte technique, à ne pas afficher"))
                .addProperty("instance", new StringSchema())
                .addProperty(
                        "code",
                        new StringSchema()
                                ._enum(Arrays.stream(ErrorCode.values())
                                        .map(ErrorCode::code)
                                        .toList())
                                .description("Code stable, à traduire"))
                .addProperty(
                        "errors",
                        new ArraySchema().items(violation).description("Présent seulement pour validation_failed"));
        problem.setRequired(List.of("type", "title", "status", "detail", "instance", "code"));
        return problem;
    }
}
