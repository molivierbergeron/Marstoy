#!/usr/bin/env bash
#
# Remet le rafraîchissement du catalogue en automatique — sur ce Mac.
#
# Le workflow GitHub ne peut plus lire marstoy.com : Cloudflare défie tout ce
# qui n'est pas un navigateur, et un runner n'a pas de session graphique. La
# collecte doit donc tourner là où un Chrome peut s'ouvrir, c'est-à-dire ici.
#
# On installe un LaunchAgent : le planificateur de macOS, dans la session de
# l'utilisateur — ce qui est indispensable, un service système n'aurait pas
# d'écran où ouvrir Chrome. Si le Mac dort à l'heure dite, launchd lance la
# tâche au réveil plutôt que de sauter la semaine.
#
# Rendez-vous : le lundi et le vendredi à 9 h 17. La tâche se réveille toutes
# les demi-heures, et à chaque ouverture de session, mais ne collecte que si le
# catalogue est plus ancien que le dernier rendez-vous passé, et seulement Mac
# ouvert. Un passage raté est retenté deux heures plus tard, au lieu du
# lendemain : jusqu'au 28 décembre 2026, un seul essai par jour, fait Mac fermé,
# laissait le catalogue en plan des jours durant.
#
#   bash install-schedule.sh              # installe (lundi et vendredi, 9 h 17)
#   JOURS='1 3 5' bash install-schedule.sh  # lundi, mercredi et vendredi
#   HEURE=20 bash install-schedule.sh     # rendez-vous à 20 h 00
#   AGE=14 bash install-schedule.sh       # filet : rafraîchir au-delà de 14 jours
#   bash install-schedule.sh --remove     # désinstalle
#
# Rien n'est envoyé à GitHub par ce script : il se contente de programmer
# refresh-local.sh, qui pousse lui-même quand la collecte aboutit.

set -euo pipefail

DEPOT="${MARSTOY_DIR:-$HOME/Marstoy}"
URL='https://github.com/molivierbergeron/Marstoy.git'
BRANCHE='claude/marstoy-iphone-lego-images-r7u3nd'

ETIQUETTE='com.marstoy.refresh'
PLIST="$HOME/Library/LaunchAgents/$ETIQUETTE.plist"
JOURNAL="$DEPOT/refresh.log"

# 9 h 17 par défaut : une heure ouvrable, où un portable a des chances d'être
# ouvert. L'heure n'est pas dans le calendrier de launchd : c'est le script qui
# compare au dernier rendez-vous, à chaque réveil de la tâche.
HEURE="${HEURE:-9}"
MINUTE="${MINUTE:-17}"
AGE="${AGE:-7}"
# 0 = dimanche, 1 = lundi … 5 = vendredi, 6 = samedi.
JOURS="${JOURS:-1 5}"

# --- Désinstallation -------------------------------------------------------

if [ "${1:-}" = '--remove' ]; then
  if [ -f "$PLIST" ]; then
    launchctl bootout "gui/$(id -u)/$ETIQUETTE" 2> /dev/null ||
      launchctl unload "$PLIST" 2> /dev/null || true
    launchctl bootout "gui/$(id -u)/$ETIQUETTE.demande" 2> /dev/null ||
      launchctl unload "$PLIST.demande" 2> /dev/null || true
    rm -f "$PLIST" "$HOME/Library/LaunchAgents/$ETIQUETTE.demande.plist"
    echo "✓ Rafraîchissement automatique désinstallé."
    echo "  Le raccourci du Bureau et le dépôt restent en place."
  else
    echo "Rien à désinstaller : aucun rafraîchissement automatique n'est en place."
  fi
  exit 0
fi

echo
echo "▸ Rafraîchissement automatique du catalogue"
echo

if [ "$(uname)" != 'Darwin' ]; then
  echo "✗ Ce script installe un LaunchAgent : il est propre à macOS."
  exit 1
fi

# --- Le dépôt --------------------------------------------------------------

if [ ! -d "$DEPOT/.git" ]; then
  echo "▸ Aucun dépôt dans $DEPOT — clonage"
  git clone --quiet --branch "$BRANCHE" "$URL" "$DEPOT"
fi

if [ ! -f "$DEPOT/scripts/refresh-local.sh" ]; then
  echo "✗ $DEPOT/scripts/refresh-local.sh est introuvable."
  echo "  Repars d'un clone neuf : rm -rf $DEPOT puis relance."
  exit 1
fi

# --- Le PATH, qui est le piège habituel ------------------------------------
#
# launchd ne donne presque rien : sans ça, `node` et `git` sont introuvables et
# la tâche échoue chaque semaine en silence. On inscrit donc les dossiers réels
# des outils de cette machine, pas une liste devinée.

CHEMINS=''
ajouter() {
  case ":$CHEMINS:" in
    *":$1:"*) ;;
    *) CHEMINS="${CHEMINS:+$CHEMINS:}$1" ;;
  esac
}

for outil in node git npm; do
  emplacement=$(command -v "$outil" 2> /dev/null) || {
    echo "✗ $outil est introuvable. Installe-le, puis relance."
    exit 1
  }
  ajouter "$(dirname "$emplacement")"
done
for defaut in /usr/bin /bin /usr/sbin /sbin; do ajouter "$defaut"; done

# --- Le LaunchAgent --------------------------------------------------------

# L'adresse du Worker est déjà dans le catalogue publié : inutile de la
# redemander, et impossible de se tromper en la recopiant.
MARSTOY_API="${MARSTOY_API:-$(node -p "
  try { require('$DEPOT/site/data/catalog.json').api.favorites || '' } catch { '' }
" 2> /dev/null)}"

mkdir -p "$HOME/Library/LaunchAgents"

cat > "$PLIST" <<PLIST_FIN
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$ETIQUETTE</string>

  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$DEPOT/scripts/refresh-local.sh</string>
    <string>--si-perime</string>
  </array>

  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$CHEMINS</string>
    <key>HOME</key>
    <string>$HOME</string>
    <key>MARSTOY_DIR</key>
    <string>$DEPOT</string>
    <key>MARSTOY_AGE_MAX_JOURS</key>
    <string>$AGE</string>
    <key>MARSTOY_JOURS</key>
    <string>$JOURS</string>
    <key>MARSTOY_HEURE</key>
    <string>$HEURE</string>
    <key>MARSTOY_MINUTE</key>
    <string>$MINUTE</string>
  </dict>

  <!-- Toutes les demi-heures : le script ressort en une seconde, sans rien
       écrire, quand il n'y a rien à faire. C'est ce qui permet de rattraper
       dans la demi-heure un rendez-vous manqué, une fois le Mac ouvert. -->
  <key>StartInterval</key>
  <integer>1800</integer>

  <key>StandardOutPath</key>
  <string>$JOURNAL</string>
  <key>StandardErrorPath</key>
  <string>$JOURNAL</string>

  <!-- À l'ouverture de session aussi : un Mac resté fermé plusieurs jours
       rattrape dès qu'on le rallume, sans attendre la prochaine heure dite.
       Sans conséquence quand le catalogue est frais — le script ressort en
       une seconde. -->
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
PLIST_FIN

# Recharger plutôt qu'empiler : une deuxième installation ne doit pas donner
# deux tâches qui se marchent dessus.
launchctl bootout "gui/$(id -u)/$ETIQUETTE" 2> /dev/null ||
  launchctl unload "$PLIST" 2> /dev/null || true

if ! launchctl bootstrap "gui/$(id -u)" "$PLIST" 2> /dev/null; then
  launchctl load "$PLIST"
fi

# --- La tâche qui relève les demandes du site ------------------------------
#
# Le bouton ⟳ de la page dépose une demande chez Cloudflare ; cette tâche vient
# la chercher toutes les cinq minutes. Sans demande, elle sort en une seconde :
# c'est ce qui permet de la réveiller aussi souvent sans rien coûter.

ETIQUETTE_DEMANDE="$ETIQUETTE.demande"
PLIST_DEMANDE="$HOME/Library/LaunchAgents/$ETIQUETTE_DEMANDE.plist"

if [ -n "${MARSTOY_API:-}" ]; then
  cat > "$PLIST_DEMANDE" <<PLIST_FIN
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$ETIQUETTE_DEMANDE</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$DEPOT/scripts/refresh-local.sh</string>
    <string>--si-demande</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$CHEMINS</string>
    <key>HOME</key>
    <string>$HOME</string>
    <key>MARSTOY_DIR</key>
    <string>$DEPOT</string>
    <key>MARSTOY_API</key>
    <string>$MARSTOY_API</string>
  </dict>
  <key>StartInterval</key>
  <integer>300</integer>
  <key>StandardOutPath</key>
  <string>$JOURNAL</string>
  <key>StandardErrorPath</key>
  <string>$JOURNAL</string>
  <key>RunAtLoad</key>
  <false/>
</dict>
</plist>
PLIST_FIN

  launchctl bootout "gui/$(id -u)/$ETIQUETTE_DEMANDE" 2> /dev/null ||
    launchctl unload "$PLIST_DEMANDE" 2> /dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST_DEMANDE" 2> /dev/null ||
    launchctl load "$PLIST_DEMANDE"
fi

echo "✓ Le catalogue se rafraîchira tout seul, sans que tu y penses."
echo
NOMS=(dimanche lundi mardi mercredi jeudi vendredi samedi)
LISTE=''
for j in $JOURS; do LISTE="${LISTE:+$LISTE, }${NOMS[$((j % 7))]}"; done
echo "  Rafraîchissement : $LISTE, à ${HEURE}h$(printf '%02d' "$MINUTE")."
echo "  Le Mac vérifie toutes les demi-heures, mais ne collecte que si un"
echo "  rendez-vous est passé depuis le dernier catalogue, et Mac ouvert."
echo
echo "  Mac fermé au moment prévu ? Il rattrape dans la demi-heure qui suit"
echo "  son ouverture. Un essai raté est retenté deux heures plus tard, et une"
echo "  notification te prévient."
echo
echo "  Une fenêtre Chrome s'ouvre pendant la collecte — c'est elle qui passe"
echo "  le contrôle Cloudflare, elle ne peut pas être évitée."
echo "  Journal : $JOURNAL"
echo
echo "  Lancer tout de suite pour vérifier :  launchctl start $ETIQUETTE"
echo "  Arrêter l'automatisation           :  bash $DEPOT/scripts/install-schedule.sh --remove"
echo
