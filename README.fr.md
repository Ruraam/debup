<div align="center">

<img src="assets/debup-animated.svg" alt="debup" width="560">

# debup

> **Document status: current** (debup 5.0.0, commit `49e465e`) — see [Document status](docs/DOCUMENT-STATUS.md).

### Le pont entre GitHub Releases et APT.

**Découvrir · Inspecter · Installer · Suivre · Mettre à jour**

Un gestionnaire de paquets libre et léger pour Debian et Ubuntu, reliant APT aux paquets `.deb` compatibles publiés sur GitHub Releases.

<p>
<a href="https://github.com/Ruraam/debup/releases"><img src="https://img.shields.io/github/v/release/Ruraam/debup?style=for-the-badge&color=16a34a" alt="Dernière version"></a>
<a href="https://github.com/Ruraam/debup/actions"><img src="https://img.shields.io/github/actions/workflow/status/Ruraam/debup/installer-validation.yml?branch=main&style=for-the-badge&label=CI" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--3.0-2563eb?style=for-the-badge" alt="GPL-3.0"></a>
<a href="https://www.gnu.org/software/bash/"><img src="https://img.shields.io/badge/shell-Bash-4EAA25?style=for-the-badge&logo=gnubash&logoColor=white" alt="Bash"></a>
</p>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md)

**[📘 Guide utilisateur (FR)](docs/GUIDE_FR.md)** · **[🇬🇧 User guide](docs/USER_GUIDE.md)** · [Versions](https://github.com/Ruraam/debup/releases) · [Problèmes](https://github.com/Ruraam/debup/issues) · **[Guía en español](docs/GUIA_ES.md)**

**[Télécharger la dernière version](https://github.com/Ruraam/debup/releases/latest) · [Installation](#-installation) · [Démarrage rapide](#-démarrage-rapide)**

</div>

---

## Pourquoi debup ?

L'écosystème Debian est fiable. GitHub Releases héberge des milliers de projets upstream. debup relie ces deux univers dans un workflow basé sur APT : découvrir les paquets compatibles, les inspecter, les installer nativement et suivre leurs mises à jour.

> **Ce n'est pas un sandbox :** les paquets GitHub `.deb` sont installés comme des paquets natifs. Leurs scripts mainteneur peuvent s'exécuter avec les privilèges root.

## APT et GitHub dans un même flux de travail

| Objectif | Commande |
|---|---|
| Découvrir des paquets | `dbp search terminal` |
| Inspecter un paquet upstream | `dbp inspect Ruraam/Uraam` |
| Installer et suivre une release GitHub | `dbp install Ruraam/Uraam` |
| Simuler les mises à jour | `dbp upgrade --dry-run` |

## ✨ Fonctionnalités

| Fonction | Description |
|---|---|
| 🔎 **Recherche unifiée** | Recherche simultanément dans APT et les GitHub Releases compatibles. |
| 📦 **Installation directe** | Installe depuis APT ou un dépôt GitHub (`owner/repo`). |
| 🎯 **Choix de release** | Cible un tag précis avec `owner/repo@tag`. |
| 🔍 **Inspection** | Consulte les métadonnées, le contenu et les scripts mainteneur. |
| 🔐 **Intégrité** | Vérifie les sommes SHA-256 publiées avant l'installation des paquets téléchargés. |
| 🛡️ **Garde-fous APT** | Simule les transactions concernées, refuse les plans de suppression et utilise `--no-remove` lorsque cela s'applique. |
| 🔄 **Suivi des mises à jour** | Vérifie les applications GitHub suivies avec les mises à jour APT natives. |
| 🧪 **Dry-run** | Prévisualise les opérations compatibles avant application. |
| 🧾 **API JSON** | Sortie `--json` schéma 1 et recherche `--jsonl` en flux pour l’automatisation et les interfaces graphiques. |
| 📚 **Catalogue curaté** | entrées synchronisées avec descriptions, catégories et architectures déclarées. |
| 🩺 **Diagnostic & historique** | Contrôles `dbp doctor` et journal de chaque transaction. |
| 📌 **Verrouillage** | Utilise `apt-mark hold/unhold`. |
| 🌍 **Traductions** | CLI en EN, FR, DE, ES, IT et PT. |

## 🚀 Installation

**Installeur interactif (recommandé) :**

L'installeur doit provenir d'un tag de release immuable, jamais de la branche `main` qui bouge. Téléchargez-le, vérifiez son SHA-256 publié **avant** de l'exécuter, puis inspectez-le :

```bash
TAG=<tag-de-release>              # par exemple v5.0.0
EXPECTED_SHA256=<sha256-publié>    # notes de release / installer.sh.sha256
curl -fsSLO "https://raw.githubusercontent.com/Ruraam/debup/${TAG}/installer.sh"
printf '%s  installer.sh\n' "$EXPECTED_SHA256" | sha256sum -c -
less installer.sh
bash installer.sh
```

**Installation non interactive :**

```bash
bash installer.sh --yes
```

L'installeur vise la même release épinglée, refuse un tag différent et vérifie la somme SHA-256 du `.deb` avant installation. Il épingle aussi l'empreinte de la clé du dépôt APT `0F43E2925658EB3CAC8BA4B6B3C2F87E36A62AE2` avant de lui faire confiance. Une somme SHA-256 prouve l'**intégrité** (le fichier reçu est celui publié), pas l'**authenticité** de l'éditeur : celle-ci vient de l'empreinte GPG épinglée ou du dépôt APT signé. Lisez l'installeur et ses avertissements de confiance avant exécution.

**Installation alternative via deb-get :**

Si vous utilisez déjà [deb-get](https://github.com/wimpysworld/deb-get), debup est disponible dans son catalogue officiel ([PR d'intégration #2209](https://github.com/wimpysworld/deb-get/pull/2209)).

```bash
deb-get install debup
```

**Mise à niveau via APT :**

```bash
sudo apt update
sudo apt upgrade debup
```

Pour les installations depuis une release ou les sources :

```bash
dbp upgrade
```

## 🖥️ Aperçu de l'installateur

L'installateur interactif propose trois méthodes : le dépôt APT officiel, la dernière release GitHub ou une compilation locale depuis les sources.

<div align="center">
  <img src="assets/installer_menu1.jpg" alt="Installateur interactif debup présentant les trois méthodes d'installation" width="560">
  <p><em>Choisissez la méthode adaptée à votre système.</em></p>
</div>

## 🆕 Nouveautés de la 5.0

- **API JSON (schéma 1) :** `dbp --json` pour la recherche (y compris le flux NDJSON), le catalogue, l’inspection, les statistiques, la configuration, le diagnostic, l’historique et les transactions — JSON pur sur stdout, jetons jamais affichés. Voir [docs/JSON-API.md](docs/JSON-API.md).
- **Plans transactionnels :** installations, suppressions et mises à jour simulent d’abord, prévisualisent leur plan, puis s’appliquent seulement après confirmation explicite et re-vérification ; les plans peuvent être annulés et expirent après 24 heures.
- **Catalogue curaté :** entrées synchronisées depuis deb-get avec descriptions, catégories et architectures déclarées.
- **Historique, diagnostic, annulation :** chaque transaction est journalisée, `dbp doctor` diagnostique le système, et `dbp undo` réinstalle une version GitHub précédente vérifiée après une simulation.

## ⚡ Démarrage rapide

```bash
# Rechercher dans les deux sources
dbp search terminal

# Inspecter un projet avant installation
dbp info Ruraam/Uraam
dbp inspect Ruraam/Uraam

# Installer et suivre un paquet GitHub
dbp install Ruraam/Uraam

# Installer un paquet APT natif
dbp install ripgrep

# Vérifier les mises à jour (action par défaut)
dbp

# Appliquer les mises à jour disponibles
dbp upgrade

# Prévisualiser sans appliquer les changements
dbp upgrade --dry-run

# Lister les sources GitHub suivies
dbp list

# JSON lisible par machine (schéma 1)
dbp --json search terminal
dbp --json install Ruraam/Uraam        # plan seulement : prévisualise, n’applique jamais
dbp --json install --apply <transaction_id>
dbp --json plan --cancel <transaction_id>
dbp doctor
dbp history
```

Pour installer une release précise : `dbp install proprietaire/depot@tag`.

## 🧭 Référence des commandes

| Commande | Alias | Action |
|---|---|---|
| `install <repo/paquet>` | `-i`, `-a` | Installer un paquet GitHub ou APT |
| `search <requête>` | `-s` | Rechercher dans APT et GitHub |
| `info <owner/repo>` | `-f` | Afficher les métadonnées et assets |
| `inspect <owner/repo>` | `-I` | Inspecter les fichiers et scripts |
| `update` | `-v`, sans argument | Vérifier les mises à jour |
| `upgrade` | `-u` | Appliquer les mises à jour |
| `list` | `-l` | Lister les sources suivies |
| `remove <paquet>` | `-r` | Purger (simulé et encadré) et retirer le suivi |
| `pin <paquet>` / `unpin <paquet>` | `-p` / `-n` | Bloquer ou débloquer un paquet |
| `stats` | `-S` | État des paquets, caches et API |
| `history` | — | Afficher les transactions passées |
| `doctor` | — | Diagnostiquer dpkg, les sources, le cache et le quota |
| `token [PAT]` | `-t` | Configurer un token GitHub |
| `clean` | `-c` | Nettoyer les caches pris en charge |
| `help` | `-h` | Afficher l'aide |

Les options sont spécifiques aux commandes : `--dry-run` / `-d` prévisualise les opérations compatibles ; `--yes` / `-y` accepte les confirmations prises en charge. Ajoutez `--json` pour l’API JSON schéma 1 (`--jsonl` avec `search` pour diffuser les résultats en NDJSON). Lancez `dbp help` pour obtenir l'aide exacte de votre version.

## 🔐 Modèle de sécurité

- L'installeur APT épingle l'empreinte primaire GPG attendue avant de faire confiance à la clé du dépôt.
- Le dépôt APT Debup est épinglé sous la priorité Debian (`Pin-Priority: 100`, `990` pour `debup` lui-même) afin de ne jamais masquer un paquet Debian de même nom ; les métadonnées du dépôt portent un `Valid-Until` borné.
- Les téléchargements GitHub Releases sont comparés aux sommes SHA-256 publiées lorsque celles-ci sont disponibles.
- Une somme prouve la cohérence avec le fichier de checksum publié ; elle n'authentifie pas à elle seule l'éditeur.
- Les scripts mainteneur Debian peuvent s'exécuter en root. Inspectez les paquets inconnus avec `dbp inspect`.
- debup simule les transactions APT concernées et refuse les plans risqués (suppressions inattendues, paquets essentiels ou protégés) ; `--no-remove` est aussi utilisé lorsque cela s'applique.
- Les paquets installés sont natifs. **debup ne sandboxe pas les applications.**

Consultez **[Sécurité, vérification et limites](docs/GUIDE_FR.md#inspection-et-intégrité)** avant d'installer un logiciel provenant d'un éditeur inconnu.

## 📚 Documentation

- **[Guide utilisateur et administrateur (FR)](docs/GUIDE_FR.md)**
- **[User & administrator guide (EN)](docs/USER_GUIDE.md)**
- **[Guía completa en español](docs/GUIA_ES.md)**
- [Historique des versions](https://github.com/Ruraam/debup/releases)
- [GitHub Actions](https://github.com/Ruraam/debup/actions)
- [Signaler un problème](https://github.com/Ruraam/debup/issues)

## 📡 Publication du dépôt APT

Les releases GitHub stables sont configurées pour déclencher le publisher APT réutilisable après la construction du paquet Debian. Les pré-releases sont exclues. La publication nécessite le secret GitHub `GPG_PRIVATE_KEY`, dont l'empreinte primaire doit correspondre à celle épinglée dans l'installeur.

Debup 5.0.0 a été publié par ce chemin et validé de bout en bout : construction de la release, dépôt GitHub Pages signé servant la 5.0.0, et mise à jour cliente depuis la série expérimentale en préservant sources, jetons et paquets suivis.

## 🧩 Compatibilité

debup cible Debian et les systèmes basés sur Ubuntu utilisant APT et dpkg. Le paquet debup est indépendant de l'architecture ; la sélection des binaires GitHub vérifie l'architecture de la machine et les alias de nommage pris en charge. La compatibilité avec d'autres dérivées peut varier.

## 🤝 Contribution

Les pull requests ciblées, rapports de bugs reproductibles et cas de test sont les bienvenus. Indiquez la distribution, l'architecture, la version de debup et la commande/sortie exacte lors d'un signalement.

## Soutenir debup

Si debup vous est utile, vous pouvez attribuer une étoile au dépôt ou le partager avec les utilisateurs Debian et Ubuntu.

## 📄 Licence

[GNU General Public License v3.0](LICENSE).

<div align="center">

**Conçu pour Debian. Connecté aux projets upstream.** 🐧

</div>

## Projets associés

[URAAM](https://github.com/Ruraam/Uraam) · [Omnish](https://github.com/Ruraam/Omnish) · [ULPM](https://github.com/Ruraam/ulpm) · [BubbleOS](https://github.com/Ruraam/Bubbleos) · [BubbleWM](https://github.com/Ruraam/BubbleWM) · [BubbleTerm](https://github.com/Ruraam/BubbleTerm)

[Ruraam Technologies](https://ruraam.github.io/?v=2)
