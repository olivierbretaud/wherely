package app.wherely.engine.exceptions;

/** Action incompatible avec l'état actuel des données, par exemple une valeur déjà prise. Réponse : 409. */
public class ConflictException extends RuntimeException {

    /** @param message détail pour les logs, jamais renvoyé à l'appelant */
    public ConflictException(String message) {
        super(message);
    }
}
