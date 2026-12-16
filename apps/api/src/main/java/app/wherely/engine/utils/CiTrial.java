package app.wherely.engine.utils;

/** Essai de la CI (WHR-131) : code volontairement sans test, à ne pas fusionner. */
public final class CiTrial {

    private CiTrial() {}

    public static String describeDistance(double meters) {
        if (meters < 0) {
            throw new IllegalArgumentException("La distance doit être positive");
        }
        if (meters < 1000) {
            long rounded = Math.round(meters);
            return rounded + " m";
        }
        double kilometers = meters / 1000;
        if (kilometers < 10) {
            double rounded = Math.round(kilometers * 10) / 10.0;
            return rounded + " km";
        }
        long rounded = Math.round(kilometers);
        return rounded + " km";
    }

    public static String describeDuration(long minutes) {
        if (minutes < 0) {
            throw new IllegalArgumentException("La durée doit être positive");
        }
        long days = minutes / 1440;
        long hours = minutes % 1440 / 60;
        long remaining = minutes % 60;
        StringBuilder text = new StringBuilder();
        if (days > 0) {
            text.append(days).append(" j ");
        }
        if (hours > 0) {
            text.append(hours).append(" h ");
        }
        if (remaining > 0 || text.isEmpty()) {
            text.append(remaining).append(" min");
        }
        return text.toString().trim();
    }
}
