import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const lire = (f) => readFile(path.join(root, f), 'utf8');

// Du 25 au 28 décembre 2026, quatre passages ont échoué sans que personne le
// voie : un seul essai par jour, fait pendant un réveil de maintenance du Mac
// fermé, un journal sans date, et des fichiers produits laissés en plan qui
// bloquaient la mise à jour suivante. Chaque garde-fou ci-dessous répond à l'un
// de ces quatre points.

test('la tâche repasse toutes les demi-heures, sans heure fixe', async () => {
  const plan = await lire('scripts/install-schedule.sh');
  assert.match(plan, /<key>StartInterval<\/key>\s*\n\s*<integer>1800<\/integer>/);
  assert.doesNotMatch(plan, /StartCalendarInterval/);
});

test('rien ne se lance Mac fermé', async () => {
  const refresh = await lire('scripts/refresh-local.sh');
  assert.match(refresh, /AppleClamshellState/);
  // Après le test du rendez-vous, pour ne rien écrire quand il n'y a rien à faire.
  assert.ok(refresh.indexOf('if mac_ferme; then\n    echo') > refresh.indexOf('rendezVousManque'));
  // Une demande du site n'est effacée que si on va vraiment collecter.
  assert.ok(refresh.indexOf('-X DELETE') > refresh.indexOf('if mac_ferme; then\n    # La demande reste'));
});

test('un échec est signalé, daté, et retenté plus tard', async () => {
  const refresh = await lire('scripts/refresh-local.sh');
  assert.match(refresh, /trap signaler_echec EXIT/);
  assert.match(refresh, /display notification/);
  assert.match(refresh, /ATTENTE_APRES_ECHEC_MIN="\$\{MARSTOY_ATTENTE_ECHEC_MIN:-120\}"/);
  assert.match(refresh, /date '\+%Y-%m-%d %H:%M'/);
  const gitignore = await lire('.gitignore');
  assert.ok(gitignore.split('\n').map((l) => l.trim()).includes('.marstoy-echec'));
});

test('des fichiers produits laissés en plan ne bloquent plus la mise à jour', async () => {
  const refresh = await lire('scripts/refresh-local.sh');
  assert.match(refresh, /git checkout --quiet -- data site\/data/);
  // Et seulement eux : du vrai code modifié reste intouché.
  assert.match(refresh, /hors_donnees_locales=\$\(git diff --name-only HEAD -- \. ':\(exclude\)data' ':\(exclude\)site\/data'/);
});
