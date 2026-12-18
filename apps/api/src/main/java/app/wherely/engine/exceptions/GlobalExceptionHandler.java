package app.wherely.engine.exceptions;

import jakarta.servlet.http.HttpServletRequest;
import java.net.URI;
import java.net.URISyntaxException;
import java.util.List;
import java.util.stream.Stream;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.firewall.RequestRejectedException;
import org.springframework.validation.FieldError;
import org.springframework.validation.ObjectError;
import org.springframework.validation.method.ParameterErrors;
import org.springframework.validation.method.ParameterValidationResult;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.context.request.ServletWebRequest;
import org.springframework.web.context.request.WebRequest;
import org.springframework.web.method.annotation.HandlerMethodValidationException;
import org.springframework.web.servlet.mvc.method.annotation.ResponseEntityExceptionHandler;

/**
 * Convertit toute erreur en Problem Details, avec un {@code code} stable. Le message d'une exception n'est jamais
 * renvoyé : il peut contenir une donnée privée ou révéler qu'une ressource existe.
 */
@RestControllerAdvice
class GlobalExceptionHandler extends ResponseEntityExceptionHandler {

    private static final Logger LOG = LoggerFactory.getLogger(GlobalExceptionHandler.class);

    @ExceptionHandler
    ProblemDetail handle(ResourceNotFoundException exception, HttpServletRequest request) {
        return businessProblem(ErrorCode.NOT_FOUND, exception, request);
    }

    @ExceptionHandler
    ProblemDetail handle(AccessForbiddenException exception, HttpServletRequest request) {
        return businessProblem(ErrorCode.FORBIDDEN, exception, request);
    }

    @ExceptionHandler
    ProblemDetail handle(ConflictException exception, HttpServletRequest request) {
        return businessProblem(ErrorCode.CONFLICT, exception, request);
    }

    /** Refus de Spring Security, levé dans un filtre ({@code SecurityConfig}), un controller ou un service. */
    @ExceptionHandler
    ProblemDetail handle(AccessDeniedException exception, HttpServletRequest request) {
        return businessProblem(ErrorCode.FORBIDDEN, exception, request);
    }

    /** Pas de log : toute requête sans connexion passe ici. */
    @ExceptionHandler
    ProblemDetail handle(AuthenticationException exception, HttpServletRequest request) {
        return problem(ErrorCode.UNAUTHORIZED, ErrorCode.UNAUTHORIZED.status(), request);
    }

    /** Le message peut contenir la valeur d'un en-tête, donc un jeton : il ne va pas dans les logs. */
    @ExceptionHandler
    ProblemDetail handle(RequestRejectedException exception, HttpServletRequest request) {
        LOG.info("Requête refusée par le pare-feu HTTP");
        return problem(ErrorCode.MALFORMED_REQUEST, ErrorCode.MALFORMED_REQUEST.status(), request);
    }

    @ExceptionHandler
    ProblemDetail handle(Exception exception, HttpServletRequest request) {
        LOG.error("Erreur inattendue", exception);
        return problem(ErrorCode.INTERNAL_ERROR, ErrorCode.INTERNAL_ERROR.status(), request);
    }

    @Override
    protected ResponseEntity<Object> handleMethodArgumentNotValid(
            MethodArgumentNotValidException exception, HttpHeaders headers, HttpStatusCode status, WebRequest request) {
        // Paramètres regroupés dans un objet : un mauvais type se traite comme pour un paramètre simple
        if (exception.getFieldErrors().stream().anyMatch(FieldError::isBindingFailure)) {
            return handleExceptionInternal(exception, null, headers, status, request);
        }
        var violations = exception.getAllErrors().stream()
                .map(GlobalExceptionHandler::violation)
                .toList();
        return handleExceptionInternal(
                exception, validationProblem(violations, servletRequest(request)), headers, status, request);
    }

    @Override
    protected ResponseEntity<Object> handleHandlerMethodValidationException(
            HandlerMethodValidationException exception,
            HttpHeaders headers,
            HttpStatusCode status,
            WebRequest request) {
        // Valeur de retour invalide : c'est l'API qui a un défaut, pas la requête
        if (exception.isForReturnValue()) {
            return handleExceptionInternal(exception, null, headers, status, request);
        }
        var violations = exception.getParameterValidationResults().stream()
                .flatMap(GlobalExceptionHandler::violations)
                .toList();
        return handleExceptionInternal(
                exception, validationProblem(violations, servletRequest(request)), headers, status, request);
    }

    /** Passage commun de toutes les erreurs de Spring MVC : 404, 405, 406, 415, corps illisible… */
    @Override
    protected ResponseEntity<Object> handleExceptionInternal(
            Exception exception, Object body, HttpHeaders headers, HttpStatusCode status, WebRequest request) {
        if (status.is5xxServerError()) {
            LOG.error("Erreur inattendue", exception);
        }
        var isValidation = body instanceof ProblemDetail problem
                && problem.getProperties() != null
                && problem.getProperties().containsKey("errors");
        var content = isValidation ? body : problem(ErrorCode.of(status), status, servletRequest(request));
        return super.handleExceptionInternal(exception, content, headers, status, request);
    }

    private static ProblemDetail businessProblem(ErrorCode code, Exception exception, HttpServletRequest request) {
        LOG.info("{} : {}", code.code(), exception.getMessage());
        return problem(code, code.status(), request);
    }

    private static ProblemDetail validationProblem(List<FieldViolation> violations, HttpServletRequest request) {
        var problem = problem(ErrorCode.VALIDATION_FAILED, ErrorCode.VALIDATION_FAILED.status(), request);
        problem.setProperty("errors", violations);
        return problem;
    }

    private static ProblemDetail problem(ErrorCode code, HttpStatusCode status, HttpServletRequest request) {
        var problem = ProblemDetail.forStatusAndDetail(status, code.detail());
        // Spring ne remplit ni type ni instance
        problem.setType(URI.create("about:blank"));
        problem.setInstance(instance(request));
        problem.setProperty("code", code.code());
        return problem;
    }

    /** Tomcat accepte des chemins que java.net.URI refuse, comme {@code /a[1]} : ils ne doivent pas faire échouer la réponse. */
    private static URI instance(HttpServletRequest request) {
        try {
            return new URI(request.getRequestURI());
        } catch (URISyntaxException _) {
            return URI.create("about:blank");
        }
    }

    private static HttpServletRequest servletRequest(WebRequest request) {
        return ((ServletWebRequest) request).getRequest();
    }

    private static Stream<FieldViolation> violations(ParameterValidationResult result) {
        // Renseigné quand la valeur refusée est un élément d'une liste
        var index = result.getContainerIndex() == null ? "" : "[" + result.getContainerIndex() + "]";
        if (result instanceof ParameterErrors errors) {
            return errors.getAllErrors().stream()
                    .map(GlobalExceptionHandler::violation)
                    .map(violation -> violation.inElement(index));
        }
        var parameter = result.getMethodParameter();
        if (parameter.hasParameterAnnotation(RequestBody.class)) {
            // Le corps n'a pas de nom pour l'appelant : celui de la variable Java ne doit pas sortir
            return result.getResolvableErrors().stream()
                    .map(error -> FieldViolation.of(null, error).inElement(index));
        }
        var field = parameter.getParameterName() + index;
        return result.getResolvableErrors().stream().map(error -> FieldViolation.of(field, error));
    }

    private static FieldViolation violation(ObjectError error) {
        // Règle portant sur l'objet entier : pas de champ, le nom de l'objet est un nom de classe Java
        var field = error instanceof FieldError fieldError ? fieldError.getField() : null;
        return FieldViolation.of(field, error);
    }
}
