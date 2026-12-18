package app.wherely.engine.config;

import jakarta.servlet.DispatcherType;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletRequestWrapper;
import jakarta.servlet.http.HttpServletResponse;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpHeaders;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.firewall.RequestRejectedHandler;
import org.springframework.security.web.header.writers.ReferrerPolicyHeaderWriter.ReferrerPolicy;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;
import org.springframework.web.servlet.HandlerExceptionResolver;

/** Toute route est fermée, sauf celles ouvertes ici : un endpoint oublié n'est jamais public. */
@Configuration
public class SecurityConfig {

    // Les refus naissent dans les filtres : confiés à GlobalExceptionHandler, ils ont le même format que les autres
    private final HandlerExceptionResolver errors;

    SecurityConfig(@Qualifier("handlerExceptionResolver") HandlerExceptionResolver errors) {
        this.errors = errors;
    }

    // S4502 (CSRF désactivé) : sans risque tant que l'API n'utilise aucun cookie.
    // À revoir au sprint 3, avec le cookie du refresh token
    @SuppressWarnings("java:S4502")
    @Bean
    SecurityFilterChain securityFilterChain(
            HttpSecurity http, @Value("${springdoc.api-docs.enabled}") boolean apiDocsEnabled) {
        return http.authorizeHttpRequests(routes -> {
                    // Page d'erreur interne de Spring Boot ; une requête directe sur /error reste refusée
                    routes.dispatcherTypeMatchers(DispatcherType.ERROR).permitAll();
                    routes.requestMatchers("/actuator/health").permitAll();
                    if (apiDocsEnabled) {
                        routes.requestMatchers("/v3/api-docs").permitAll();
                    }
                    routes.anyRequest().authenticated();
                })
                .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .csrf(AbstractHttpConfigurer::disable)
                .logout(AbstractHttpConfigurer::disable)
                .cors(Customizer.withDefaults())
                // X-Content-Type-Options et HSTS (requêtes HTTPS) : réglages par défaut de Spring Security
                .headers(headers -> headers.contentSecurityPolicy(
                                csp -> csp.policyDirectives("default-src 'none'; frame-ancestors 'none'"))
                        .referrerPolicy(referrer -> referrer.policy(ReferrerPolicy.STRICT_ORIGIN_WHEN_CROSS_ORIGIN)))
                .exceptionHandling(refusals ->
                        refusals.authenticationEntryPoint(this::refuse).accessDeniedHandler(this::refuse))
                .build();
    }

    /**
     * Requête refusée par le pare-feu HTTP de Spring Security, par exemple une adresse avec {@code //}. Ce refus précède
     * les filtres : sa réponse n'a pas les en-têtes de sécurité.
     */
    @Bean
    RequestRejectedHandler requestRejectedHandler() {
        return this::refuse;
    }

    @Bean
    CorsConfigurationSource corsConfigurationSource(@Value("${app.url}") String frontOrigin) {
        var cors = new CorsConfiguration();
        cors.setAllowedOrigins(List.of(frontOrigin));
        cors.setAllowedMethods(List.of("GET", "POST", "PUT", "PATCH", "DELETE"));
        cors.setAllowedHeaders(List.of(HttpHeaders.AUTHORIZATION, HttpHeaders.CONTENT_TYPE));
        var source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", cors);
        return source;
    }

    private void refuse(HttpServletRequest request, HttpServletResponse response, Exception exception) {
        errors.resolveException(new WithoutAccept(request), response, null, exception);
    }

    /** Un refus a un seul format : un en-tête Accept illisible viderait le corps de la réponse. */
    private static class WithoutAccept extends HttpServletRequestWrapper {

        WithoutAccept(HttpServletRequest request) {
            super(request);
        }

        @Override
        public String getHeader(String name) {
            return HttpHeaders.ACCEPT.equalsIgnoreCase(name) ? null : super.getHeader(name);
        }

        @Override
        public Enumeration<String> getHeaders(String name) {
            return HttpHeaders.ACCEPT.equalsIgnoreCase(name) ? Collections.emptyEnumeration() : super.getHeaders(name);
        }
    }
}
