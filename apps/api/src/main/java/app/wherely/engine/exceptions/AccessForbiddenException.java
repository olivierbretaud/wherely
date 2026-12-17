package app.wherely.engine.exceptions;

/** Appelant connu, mais sans le droit de faire cette action. Réponse : 403. */
public class AccessForbiddenException extends RuntimeException {

    /** @param message détail pour les logs, jamais renvoyé à l'appelant */
    public AccessForbiddenException(String message) {
        super(message);
    }
}
