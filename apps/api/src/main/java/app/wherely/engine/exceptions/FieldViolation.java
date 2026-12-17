package app.wherely.engine.exceptions;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.util.Locale;
import org.springframework.context.MessageSourceResolvable;

/**
 * Valeur refusée par une règle de validation.
 *
 * @param field chemin du champ, par exemple {@code items[0].name}, ou nom du paramètre ; absent de la réponse si la
 *     règle porte sur l'objet entier
 * @param code règle non respectée, par exemple {@code not_blank}
 */
record FieldViolation(
        @JsonInclude(JsonInclude.Include.NON_NULL) String field, String code) {

    /** Situe la violation dans un élément de liste, par exemple {@code [1]} ; un indice vide ne change rien. */
    FieldViolation inElement(String index) {
        if (index.isEmpty()) {
            return this;
        }
        return new FieldViolation(field == null ? index : index + "." + field, code);
    }

    static FieldViolation of(String field, MessageSourceResolvable error) {
        // Spring range les codes du plus précis au plus général : le dernier est le nom de la contrainte
        var codes = error.getCodes();
        var constraint = codes == null || codes.length == 0 ? "invalid" : codes[codes.length - 1];
        return new FieldViolation(
                field, constraint.replaceAll("(?<=[a-z0-9])(?=[A-Z])", "_").toLowerCase(Locale.ROOT));
    }
}
