package app.wherely.engine.exceptions;

/** Ressource absente, ou cachée à un appelant qui n'a pas à savoir qu'elle existe. Réponse : 404. */
public class ResourceNotFoundException extends RuntimeException {

    /** @param message détail pour les logs, jamais renvoyé à l'appelant */
    public ResourceNotFoundException(String message) {
        super(message);
    }
}
