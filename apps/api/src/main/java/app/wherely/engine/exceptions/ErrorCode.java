package app.wherely.engine.exceptions;

import java.util.Locale;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;

/**
 * Codes d'erreur stables, renvoyés dans le champ {@code code} et traduits par le front. Renommer une valeur casse le
 * contrat.
 */
public enum ErrorCode {
    VALIDATION_FAILED(HttpStatus.BAD_REQUEST, "One or more values are invalid."),
    MALFORMED_REQUEST(HttpStatus.BAD_REQUEST, "The request could not be read."),
    UNAUTHORIZED(HttpStatus.UNAUTHORIZED, "Authentication is required."),
    FORBIDDEN(HttpStatus.FORBIDDEN, "This action is not allowed."),
    NOT_FOUND(HttpStatus.NOT_FOUND, "The resource was not found."),
    METHOD_NOT_ALLOWED(HttpStatus.METHOD_NOT_ALLOWED, "This method is not supported here."),
    NOT_ACCEPTABLE(HttpStatus.NOT_ACCEPTABLE, "The requested response format is not available."),
    CONFLICT(HttpStatus.CONFLICT, "The request conflicts with the current state."),
    UNSUPPORTED_MEDIA_TYPE(HttpStatus.UNSUPPORTED_MEDIA_TYPE, "The request format is not supported."),
    INTERNAL_ERROR(HttpStatus.INTERNAL_SERVER_ERROR, "An unexpected error occurred.");

    private final HttpStatus status;
    private final String detail;

    ErrorCode(HttpStatus status, String detail) {
        this.status = status;
        this.detail = detail;
    }

    public String code() {
        return name().toLowerCase(Locale.ROOT);
    }

    HttpStatus status() {
        return status;
    }

    String detail() {
        return detail;
    }

    /** Code d'une erreur levée par Spring, dont seul le statut est connu. */
    static ErrorCode of(HttpStatusCode status) {
        for (var code : values()) {
            // Un 400 sans liste de champs refusés est une requête illisible
            if (code != VALIDATION_FAILED && code.status.value() == status.value()) {
                return code;
            }
        }
        return status.is4xxClientError() ? MALFORMED_REQUEST : INTERNAL_ERROR;
    }
}
