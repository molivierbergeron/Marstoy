// Rendez-vous de rafraîchissement : quels jours, à quelle heure.
//
// Le planificateur du Mac se réveille chaque jour et à chaque ouverture de
// session. Ce module dit s'il y a du travail : oui si le catalogue publié est
// plus ancien que le dernier rendez-vous passé. Un Mac fermé le lundi rattrape
// donc à la prochaine occasion, sans jamais collecter deux fois pour le même
// rendez-vous.
//
// Jours au format de launchd et de Date#getDay : 0 = dimanche, 1 = lundi …
// 5 = vendredi, 6 = samedi (7 accepté pour dimanche). Heure locale du Mac.

export function lireJours(texte) {
  const jours = String(texte ?? '')
    .split(/[\s,]+/)
    .filter(Boolean)
    .map((j) => Number(j) % 7);
  if (jours.length === 0 || jours.some((j) => !Number.isInteger(j) || j < 0)) {
    throw new Error(`Jours invalides : « ${texte} » (attendu par ex. « 1 5 » pour lundi et vendredi)`);
  }
  return [...new Set(jours)];
}

// Dernier rendez-vous passé (ou égal à `maintenant`), en heure locale.
export function dernierRendezVous(maintenant, jours, heure = 9, minute = 17) {
  const liste = lireJours(Array.isArray(jours) ? jours.join(' ') : jours);
  for (let recul = 0; recul <= 7; recul++) {
    const d = new Date(maintenant);
    d.setDate(d.getDate() - recul);
    d.setHours(heure, minute, 0, 0);
    if (liste.includes(d.getDay()) && d <= maintenant) return d;
  }
  return null; // inatteignable avec au moins un jour valide
}

// Le catalogue a-t-il manqué un rendez-vous ?
export function rendezVousManque(generatedAt, maintenant, jours, heure, minute) {
  const genere = new Date(generatedAt);
  if (!Number.isFinite(genere.getTime())) return true;
  const dernier = dernierRendezVous(maintenant, jours, heure, minute);
  return dernier !== null && genere < dernier;
}
