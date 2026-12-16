// Essai de la CI (WHR-131) : code volontairement sans test, à ne pas fusionner.

export function describeDistance(meters: number): string {
  if (meters < 0) {
    throw new RangeError("La distance doit être positive");
  }
  if (meters < 1000) {
    const rounded = Math.round(meters);
    return `${rounded} m`;
  }
  const kilometers = meters / 1000;
  if (kilometers < 10) {
    const rounded = Math.round(kilometers * 10) / 10;
    return `${rounded} km`;
  }
  const rounded = Math.round(kilometers);
  return `${rounded} km`;
}

export function describeDuration(minutes: number): string {
  if (minutes < 0) {
    throw new RangeError("La durée doit être positive");
  }
  const days = Math.floor(minutes / 1440);
  const hours = Math.floor((minutes % 1440) / 60);
  const remaining = minutes % 60;
  const parts: string[] = [];
  if (days > 0) {
    parts.push(`${days} j`);
  }
  if (hours > 0) {
    parts.push(`${hours} h`);
  }
  if (remaining > 0 || parts.length === 0) {
    parts.push(`${remaining} min`);
  }
  return parts.join(" ");
}
