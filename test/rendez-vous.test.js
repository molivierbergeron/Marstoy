import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { dernierRendezVous, rendezVousManque, lireJours } from '../scripts/lib/rendez-vous.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LV = '1 5'; // lundi et vendredi
// Dates en heure locale : 14 décembre 2026 = lundi.
const local = (j, h = 0, m = 0) => new Date(2026, 11, j, h, m);

test('le dernier rendez-vous est le lundi ou le vendredi précédent', () => {
  assert.deepEqual(dernierRendezVous(local(16, 12), LV, 9, 17), local(14, 9, 17)); // mercredi → lundi
  assert.deepEqual(dernierRendezVous(local(14, 8), LV, 9, 17), local(11, 9, 17)); // lundi 8 h → vendredi
  assert.deepEqual(dernierRendezVous(local(14, 9, 17), LV, 9, 17), local(14, 9, 17)); // pile à l'heure
  assert.deepEqual(dernierRendezVous(local(20, 23), LV, 9, 17), local(18, 9, 17)); // dimanche → vendredi
});

test('collecte une fois par rendez-vous, pas plus', () => {
  const lundiApresCollecte = local(14, 9, 20);
  // Lundi 9 h 17 : le catalogue date de vendredi → on collecte.
  assert.equal(rendezVousManque(local(11, 9, 20), local(14, 9, 17), LV, 9, 17), true);
  // Mardi au réveil : déjà fait lundi → rien.
  assert.equal(rendezVousManque(lundiApresCollecte, local(15, 9, 17), LV, 9, 17), false);
  // Jeudi : toujours rien.
  assert.equal(rendezVousManque(lundiApresCollecte, local(17, 9, 17), LV, 9, 17), false);
  // Vendredi 9 h 17 : on collecte.
  assert.equal(rendezVousManque(lundiApresCollecte, local(18, 9, 17), LV, 9, 17), true);
});

test('un Mac fermé le lundi rattrape à la réouverture', () => {
  // Dernier catalogue vendredi ; Mac rouvert mercredi après-midi.
  assert.equal(rendezVousManque(local(11, 9, 20), local(16, 15), LV, 9, 17), true);
});

test('catalogue illisible : on travaille', () => {
  assert.equal(rendezVousManque(undefined, local(16), LV, 9, 17), true);
});

test('jours invalides refusés, dimanche 7 accepté', () => {
  assert.throws(() => lireJours(''));
  assert.throws(() => lireJours('lundi'));
  assert.deepEqual(lireJours('7,1'), [0, 1]);
});

test('le planificateur installe lundi et vendredi par défaut', async () => {
  const plan = await readFile(path.join(root, 'scripts/install-schedule.sh'), 'utf8');
  const refresh = await readFile(path.join(root, 'scripts/refresh-local.sh'), 'utf8');
  assert.match(plan, /JOURS="\$\{JOURS:-1 5\}"/);
  assert.match(plan, /<key>MARSTOY_JOURS<\/key>/);
  assert.match(refresh, /rendezVousManque/);
});
