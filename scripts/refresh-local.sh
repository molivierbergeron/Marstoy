#!/usr/bin/env bash
#
# Rafraîchit le catalogue depuis une machine personnelle.
#
# Depuis le 11 septembre 2026, Cloudflare sert un défi JavaScript devant
# marstoy.com et les runners GitHub ne le passent pas. Une connexion domestique,
# elle, passe. Ce script fait donc chez toi ce que le workflow ne peut plus
# faire : lire la boutique, reconstruire le catalogue, et le publier.
#
# Il se lance de n'importe où, y compris sans clone préalable :
#
#   bash refresh-local.sh                 # rafraîchit, quoi qu'il arrive
#   bash refresh-local.sh --si-perime     # ne travaille que si le catalogue a vieilli
#
# Rien à installer : le build n'utilise que des modules Node natifs.

set -euo pipefail

DEPOT="${MARSTOY_DIR:-$HOME/Marstoy}"
URL='https://github.com/molivierbergeron/Marstoy.git'
BRANCHE='claude/marstoy-iphone-lego-images-r7u3nd'

# Au-delà de cet âge, le catalogue mérite un vrai passage. En deçà, `--si-perime`
# ressort sans rien faire : c'est ce qui permet au planificateur de se réveiller
# souvent — chaque jour, et à chaque ouverture de session — sans relancer une
# collecte pour autant. Un portable qu'on ouvre le mardi rattrape ainsi le lundi
# manqué, au lieu d'attendre huit jours.
AGE_MAX_JOURS="${MARSTOY_AGE_MAX_JOURS:-7}"

# Jours de rendez-vous (0 = dimanche, 1 = lundi … 5 = vendredi), à l'heure dite.
# Quand ils sont fournis, `--si-perime` travaille dès que le catalogue est plus
# ancien que le dernier rendez-vous passé, en plus du seuil d'âge ci-dessus.
JOURS="${MARSTOY_JOURS:-}"
HEURE="${MARSTOY_HEURE:-9}"
MINUTE="${MARSTOY_MINUTE:-17}"

SI_PERIME=0
SI_DEMANDE=0
case "${1:-}" in
  --si-perime) SI_PERIME=1 ;;
  # Déclenché par le bouton du site : on ne travaille que si quelqu'un l'a
  # effectivement demandé. Appelé toutes les cinq minutes, il sort en une
  # seconde le reste du temps.
  --si-demande) SI_DEMANDE=1 ;;
esac

# Où atterrit l'état local quand il faut se recaler : rien n'est jamais perdu,
# même si ce qu'on écarte n'est qu'un catalogue périmé.
SAUVEGARDE='sauvegarde-avant-recalage'

# --- Journal daté, échecs signalés ---------------------------------------
#
# Le 28 décembre 2026, on a découvert que les passages du 25 au 28 avaient tous
# échoué : le journal ne disait ni quand, ni pourquoi personne n'avait rien vu.
# Chaque passage automatique écrit donc une ligne datée, et un échec laisse une
# trace (pour attendre avant de réessayer) et une notification sur le Mac.
AUTO=$(( SI_PERIME + SI_DEMANDE ))
DEPOT_ECHEC="$DEPOT/.marstoy-echec"
# Après un échec, on attend avant de rouvrir Chrome : un défi Cloudflare qui
# bloque ne se débloque pas en cinq minutes, et une fenêtre qui surgit toutes
# les demi-heures serait pire que l'attente.
ATTENTE_APRES_ECHEC_MIN="${MARSTOY_ATTENTE_ECHEC_MIN:-120}"

horodatage() { date '+%Y-%m-%d %H:%M'; }

en_tete() {
  echo
  echo "▸ Catalogue Marstoy — rafraîchissement local — $(horodatage)"
  echo
}

signaler_echec() {
  local code=$?
  [ "$code" -eq 0 ] && return 0
  [ "$AUTO" -gt 0 ] || return 0
  date '+%s' > "$DEPOT_ECHEC" 2> /dev/null || true
  echo "✗ $(horodatage) — passage en échec (code $code). Nouvel essai dans ${ATTENTE_APRES_ECHEC_MIN} min au plus tôt."
  if command -v osascript > /dev/null 2>&1; then
    osascript -e "display notification \"La collecte a échoué. Je réessaie dans ${ATTENTE_APRES_ECHEC_MIN} min. Détails : ~/Marstoy/refresh.log\" with title \"Catalogue Marstoy\"" > /dev/null 2>&1 || true
  fi
}
trap signaler_echec EXIT

# Le couvercle fermé, Chrome ne passe pas le défi : le Mac ne se réveille alors
# que pour sa maintenance, sans écran. C'est l'explication la plus probable des
# passages ratés du 25 au 28 décembre 2026 : celui du 28 a tourné pendant un
# réveil de maintenance, avant l'ouverture du Mac à 9 h 41. On attend donc que
# le Mac soit ouvert, sans compter ça comme un échec.
mac_ferme() {
  command -v ioreg > /dev/null 2>&1 || return 1
  ioreg -r -k AppleClamshellState -d 4 2> /dev/null | grep -q '"AppleClamshellState" = Yes'
}

[ "$AUTO" -eq 0 ] && en_tete

# --- Une demande venue du site ? -------------------------------------------
#
# Le bouton de la page ne peut pas rafraîchir lui-même : Cloudflare n'accepte
# qu'un vrai navigateur. Il dépose donc une demande, que ce passage vient
# relever. Sans demande, on s'arrête ici — c'est ce qui permet de tourner
# toutes les cinq minutes sans rien coûter.
if [ "$SI_DEMANDE" = '1' ]; then
  if [ -z "${MARSTOY_API:-}" ]; then
    echo "  Aucune adresse de Worker (MARSTOY_API) — rien à relever."
    exit 0
  fi
  etat=$(curl -fsS --max-time 20 "${MARSTOY_API%/}/api/refresh" 2> /dev/null || echo '')
  case "$etat" in
    *'"pending":true'*) ;;
    *) exit 0 ;;
  esac
  if mac_ferme; then
    # La demande reste en attente (elle expire au bout d'une heure) : elle
    # sera relevée dès que le Mac sera ouvert.
    exit 0
  fi
  en_tete
  echo "▸ Demande reçue depuis le site."
  # Effacée tout de suite : une collecte lancée ne doit pas être relancée au
  # passage suivant, qui arrive dans cinq minutes.
  curl -fsS --max-time 20 -X DELETE "${MARSTOY_API%/}/api/refresh" > /dev/null 2>&1 || true
fi

# --- Vérifications, avant de faire perdre du temps -------------------------

if ! command -v node > /dev/null 2>&1; then
  echo "✗ Node.js est introuvable."
  echo "  Installe-le depuis https://nodejs.org (version 20 ou plus), puis relance."
  exit 1
fi

version_majeure=$(node -p 'process.versions.node.split(".")[0]')
if [ "$version_majeure" -lt 20 ]; then
  echo "✗ Node.js $(node -v) est trop ancien — il faut la version 20 ou plus."
  exit 1
fi

if ! command -v git > /dev/null 2>&1; then
  echo "✗ git est introuvable. Lance « xcode-select --install », puis relance."
  exit 1
fi

# --- Le dépôt --------------------------------------------------------------

if [ -d "$DEPOT/.git" ]; then
  [ "$AUTO" -eq 0 ] && echo "▸ Dépôt trouvé dans $DEPOT — mise à jour"
  cd "$DEPOT"
  git fetch --quiet origin "$BRANCHE"
  # Un passage raté laisse ses fichiers produits modifiés (data/recon.json
  # surtout). Ils ne valent rien : le passage suivant les régénère. Les garder
  # bloquait la mise à jour du dépôt, le 13 comme le 25 décembre 2026.
  if ! git diff --quiet HEAD -- data site/data 2> /dev/null; then
    hors_donnees_locales=$(git diff --name-only HEAD -- . ':(exclude)data' ':(exclude)site/data' | head -1)
    if [ -z "$hors_donnees_locales" ]; then
      echo "  ⚠ Fichiers produits laissés par un passage raté : remis à l'état en ligne."
      git reset --quiet -- data site/data
      git checkout --quiet -- data site/data
    fi
  fi
  if ! git diff --quiet || ! git diff --cached --quiet; then
    echo "  ⚠ Des modifications locales sont en cours : je ne touche à rien d'autre."
  else
    git checkout --quiet "$BRANCHE"
    if ! git merge --ff-only --quiet "origin/$BRANCHE" 2> /dev/null; then
      # Ce clone est un plan de travail, pas un dépôt de référence : un commit
      # local qui ne touche que des fichiers produits par le build n'a rien à
      # défendre — le passage qui suit les régénère. « Règle-la à la main »
      # laissait l'utilisateur bloqué devant un git divergent, pour des données
      # périmées dont personne ne voulait.
      hors_donnees=$(git diff --name-only "origin/$BRANCHE...HEAD" \
        -- . ':(exclude)data' ':(exclude)site/data' | head -1)
      locaux=$(git rev-list --count "origin/$BRANCHE..HEAD")

      if [ -z "$hors_donnees" ]; then
        echo "  ⚠ $locaux commit(s) local(aux) ne touchant que des données produites."
        echo "    Je me recale sur la version en ligne ; l'état d'avant reste"
        echo "    accessible dans la branche « $SAUVEGARDE »."
        git branch --force "$SAUVEGARDE" HEAD
        git reset --hard --quiet "origin/$BRANCHE"
      else
        echo "  ⚠ Des commits locaux touchent autre chose que les données :"
        git diff --name-only "origin/$BRANCHE...HEAD" | sed 's/^/        /'
        echo "    Je n'y touche pas. Règle-les, puis relance."
        exit 1
      fi
    fi
  fi
else
  echo "▸ Aucun dépôt dans $DEPOT — clonage"
  git clone --quiet --branch "$BRANCHE" "$URL" "$DEPOT"
  cd "$DEPOT"
fi

# --- Faut-il seulement travailler ? ----------------------------------------
#
# Le test vient après la mise à jour du dépôt : c'est la date du catalogue
# réellement publié qui tranche, pas celle d'une copie locale en retard.

if [ "$SI_PERIME" = '1' ]; then
  age=$(node -e "
    const fs = require('node:fs');
    try {
      const c = JSON.parse(fs.readFileSync('site/data/catalog.json', 'utf8'));
      const jours = (Date.now() - new Date(c.generatedAt)) / 86400000;
      console.log(Number.isFinite(jours) ? Math.floor(jours) : 9999);
    } catch {
      // Pas de catalogue lisible : on considère qu'il faut travailler.
      console.log(9999);
    }
  ")

  manque=non
  if [ -n "$JOURS" ]; then
    manque=$(MARSTOY_JOURS="$JOURS" MARSTOY_HEURE="$HEURE" MARSTOY_MINUTE="$MINUTE" node --input-type=module -e "
      import fs from 'node:fs';
      import { rendezVousManque } from './scripts/lib/rendez-vous.mjs';
      let genere = null;
      try { genere = JSON.parse(fs.readFileSync('site/data/catalog.json', 'utf8')).generatedAt; } catch {}
      const e = process.env;
      console.log(rendezVousManque(genere, new Date(), e.MARSTOY_JOURS, Number(e.MARSTOY_HEURE), Number(e.MARSTOY_MINUTE)) ? 'oui' : 'non');
    ")
  fi

  if [ "$manque" != 'oui' ] && [ "$age" -lt "$AGE_MAX_JOURS" ]; then
    # La tâche repasse toutes les demi-heures : en automatique, on se tait
    # quand il n'y a rien à faire, sinon le journal n'est plus lisible.
    [ -t 1 ] && echo "▸ Catalogue vieux de $age jour(s), à jour pour le dernier rendez-vous — rien à faire."
    rm -f "$DEPOT_ECHEC"
    exit 0
  fi
  if mac_ferme; then
    echo "▸ $(horodatage) — rendez-vous à rattraper, mais le Mac est fermé : j'attends qu'il soit ouvert."
    exit 0
  fi
  if [ -f "$DEPOT_ECHEC" ]; then
    depuis=$(( ( $(date '+%s') - $(cat "$DEPOT_ECHEC" 2> /dev/null || echo 0) ) / 60 ))
    if [ "$depuis" -lt "$ATTENTE_APRES_ECHEC_MIN" ]; then
      exit 0
    fi
  fi
  en_tete
  if [ "$manque" = 'oui' ]; then
    echo "▸ Rendez-vous manqué (jours : $JOURS, ${HEURE}h$(printf '%02d' "$MINUTE")) — rafraîchissement."
  else
    echo "▸ Catalogue vieux de $age jour(s) — rafraîchissement."
  fi
fi

# --- Le build --------------------------------------------------------------

# --- Le navigateur, seul capable de lire la boutique -----------------------
#
# Cloudflare défie tout ce qui n'est pas un navigateur. Constaté le 14 septembre
# 2026 : `fetch` est refusé depuis un runner GitHub comme depuis cette machine,
# un Chrome sans interface aussi ; un Chrome ordinaire passe.

if [ ! -d node_modules/playwright ]; then
  echo
  echo "▸ Première fois : installation de Playwright (~150 Mo, quelques minutes)"
  echo
  npm install --no-save --no-audit --no-fund playwright
  npx --yes playwright install chromium
fi

export MARSTOY_BROWSER=1

# --- Clés locales ----------------------------------------------------------
#
# `.env` est ignoré par git (voir .gitignore) : c'est le seul endroit correct
# pour une clé dans un dépôt public. Le workflow, lui, lit les secrets GitHub —
# les deux chemins n'ont pas à se connaître.
if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi

if [ -z "${BRICKSET_API_KEY:-}" ]; then
  echo "  ℹ Sans BRICKSET_API_KEY, les prix de détail LEGO déjà connus restent"
  echo "    affichés, mais ceux des nouveautés ne seront pas cherchés."
  echo "    Pour l'ajouter, une fois pour toutes :"
  echo "        echo 'BRICKSET_API_KEY=ta_clé' >> $DEPOT/.env"
  echo "    (ce fichier est ignoré par git, la clé ne partira jamais en ligne)"
  echo
fi

echo
echo "▸ Construction du catalogue"
echo "  Une fenêtre de navigateur va s'ouvrir : laisse-la travailler, ne la"
echo "  ferme pas. Elle se referme toute seule à la fin."
echo "  Compte une dizaine de minutes — près de 3000 fiches à parcourir."
echo
if ! node scripts/build-catalog.mjs; then
  echo
  echo "✗ Le build s'est arrêté en erreur — voir le message ci-dessus."
  echo "  Le catalogue publié n'a pas été touché."
  exit 1
fi

# --- Qu'est-ce qu'on a obtenu ? -------------------------------------------
#
# Attention au piège : quand la boutique refuse, le build *ne réécrit pas*
# site/data/catalog.json — il préserve l'existant. Compter ses références
# renverrait donc l'ancien chiffre et annoncerait une réussite imaginaire.
# C'est le rapport du run qui dit la vérité sur ce run-ci.

verdict=$(node -p "
  const recon = require('./data/recon.json');
  if (recon.preservedCatalog) 'bloque';
  else if ((require('./site/data/catalog.json').counts.resolved ?? 0) === 0) 'repli';
  else 'ok';
")

echo
if [ "$verdict" = 'bloque' ]; then
  echo "✗ marstoy.com n'a rien livré, même depuis cette machine."
  echo
  echo "  Le catalogue publié n'a pas été touché — rien n'est cassé, rien n'est perdu."
  echo "  Ce que la boutique a répondu :"
  node -p "
    const r = require('./data/recon.json');
    const b = r.samples?.blockedResponse;
    '    ' + (r.attempts || []).map((a) => (a.url || a.strategy) + ' → ' + a.status).join('\n    ') +
      (b ? '\n    bloqueur : ' + b.server + (b.body?.includes('Just a moment') ? ' (défi JavaScript)' : '') : '');
  "
  echo
  echo "  Le rapport complet est dans $DEPOT/data/recon.json — envoie-le moi."
  exit 1
fi

if [ "$verdict" = 'repli' ]; then
  echo "✗ La boutique n'a rien livré et le build est reparti du catalogue LEGO."
  echo "  Ces références sont calculées, sans prix : on ne publie pas ça."
  echo "  Rien n'a été envoyé. Le rapport est dans $DEPOT/data/recon.json."
  exit 1
fi

echo "✓ $(node -p "require('./site/data/catalog.json').counts.resolved") références lues sur la boutique."
echo

# --- Publication -----------------------------------------------------------

git add data site/data
if git diff --cached --quiet; then
  rm -f "$DEPOT_ECHEC"
  echo "▸ $(horodatage) — le catalogue est déjà à jour : rien à publier."
  exit 0
fi

git commit --quiet -m 'Rafraîchit le catalogue Marstoy depuis une machine locale'

echo "▸ Envoi vers GitHub"
if ! git push --quiet origin "$BRANCHE"; then
  echo
  echo "✗ Le push a échoué — c'est presque toujours l'authentification GitHub."
  echo "  Le catalogue est construit et commité localement, rien n'est perdu."
  echo "  Installe GitHub CLI puis identifie-toi :"
  echo "      brew install gh && gh auth login"
  echo "  puis relance ce script : il reprendra là où il s'est arrêté."
  exit 1
fi

rm -f "$DEPOT_ECHEC"
echo
echo "✓ $(horodatage) — publié. Le site se met à jour tout seul dans 1 à 2 minutes."
echo "  https://molivierbergeron.github.io/Marstoy/"
echo
