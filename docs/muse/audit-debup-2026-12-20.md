# Audit complet Debup — 2026-12-20

## Périmètre et méthode

- Dépôt audité : `Ruraam/debup` (l'URL fournie `Uraam/debup` redirige vers le même dépôt), branche `main`, commit `f72488bc2ad91723439f3dcb40e65639b54efd5d` du 2026-12-16, version 5.0.0.
- État GitHub vérifié : aucune issue ouverte, aucune PR ouverte. Branches anciennes présentes (docs/*, feat/debup-5.0, hardening/*, fix/*) non auditées individuellement.
- 71 fichiers. Code : monolithe `debup`/`dbp` de 4 025 lignes dupliqué à l'octet près, 6 modules partagés (~1 031 lignes), 6 locales, installeur de 789 lignes, 4 workflows, 8 fichiers de tests (1 662 lignes), catalogue de 591 entrées.
- Méthode : lecture statique complète en 4 volets (cœur CLI/transactions ; installeur/packaging/workflows ; modules JSON/cache/catalogue/historique ; tests/documentation), recoupement manuel des constats critiques, puis exécution des tests avec l'autorisation de Rom.
- Tests exécutés localement : 7/8 verts d'emblée ; `test_package_validation.sh` échoue sous umask restrictif (répertoire de contrôle `.deb` en 770 refusé par `dpkg-deb`) et passe avec `umask 022`. `bash -n` propre partout. ShellCheck non disponible dans cet environnement.
- Non vérifié : comportement APT/dpkg réel en root sur machine Debian, CI GitHub en cours, réglages GitHub (protection de branche, environnement Pages, secrets), passphrase/expiration de la clé GPG, validation matérielle S24+ au-delà du récit de `docs/VALIDATION-5.0.md`, invocation réelle par DebAI-Launcher.
- Aucune modification du dépôt, aucune issue créée, rien poussé.

## Verdict

Debup 5.0 est un produit réel et nettement durci : le chemin JSON transactionnel (plan simulé, fingerprint revérifié, refus des suppressions, checksum fail-closed, cache API fail-closed, token 0600) est au-dessus de la moyenne des outils Bash de sa catégorie, et la documentation dit honnêtement ce qu'un checksum même-éditeur ne prouve pas.

Le problème central est un **écart de garanties entre interfaces** : le chemin texte historique contourne presque toutes les protections du chemin JSON, et plusieurs promesses (`--dry-run`, plan approuvé, paquets protégés, `complete:true`, doctor) ne tiennent pas dans tous les chemins. S'y ajoute une **chaîne de confiance entièrement adossée au compte GitHub** : catalogue auto-poussé sans revue, releases re-signées rétroactivement par la clé APT officielle, installeur `curl | bash` sur branche mutable.

Classement : 3 P0 directs (destructifs sans compromission préalable), 3 P0 de conception (amplificateurs si un compte/asset amont est compromis), une vingtaine de P1, le reste en P2.

---

## P0 directs

### P0-1. `remove` texte : purge en cascade sans simulation ni protection, regex APT acceptée
`debup_remove` (`debup-pkg/usr/local/bin/debup:3579-3656`) ne valide pas le nom (seul `-*` rejeté), ne charge pas l'ensemble protégé, ne simule pas, puis `purge -y` codé en dur (3625) et `apt-get autoremove --purge -y` systématique (3647). La confirmation ne nomme que le paquet demandé.
- `debup remove libfoo` où le bureau dépend de `libfoo` purge le bureau sans montrer la liste.
- `debup remove 'lib.*' -y` est interprété par APT comme un motif et purge tout ce qui correspond.
- Le chemin JSON refuse exactement cela (2773-2796) : la protection dépend de l'interface.
Correctif : même moteur que le JSON (validation du nom, simulation, refus protégé direct/transitif, liste des purges avant confirmation), autoremove limité à la liste simulée.

### P0-2. `--dry-run` ignoré par l'apply JSON et par `config set`
`DRY_RUN` n'est testé nulle part dans `debup_tx_*_apply_*` (2584-3150) ni dans `debup_config_*` (3332-3394). `debup --json --dry-run install --apply <id>` installe réellement ; idem remove/upgrade ; `debup --dry-run config set …` écrit la configuration via sudo. C'est l'inverse de la promesse du flag, sur le chemin automation/GUI le plus exposé.
Correctif : garde unique en tête de chaque apply et de `config set`, enveloppe `applied:false`, aucun appel APT.

### P0-3. Apply remove JSON : l'autoremove final dépasse le plan approuvé
Le plan simule `purge -y --auto-remove` (2781) et publie `removals` ; l'apply exécute `purge -y` sans `--auto-remove` (2848), puis un `apt-get autoremove --purge -y` libre, hors fingerprint, sans contrôle protégé, erreurs avalées, succès rapporté (2868-2871). Des orphelins sans rapport avec la cible, approuvés par personne, sont purgés.
Correctif : appliquer exactement la commande simulée, supprimer l'autoremove libre.

## P0 de conception (chaîne de confiance)

### P0-4. Le dépôt APT re-signe toutes les releases présentes, sans provenance
`apt-repo.yml:51-73` énumère toutes les releases stables à chaque publication, vérifie `.deb` contre le digest GitHub et/ou le `SHA256SUMS` de la même release (85-117), puis signe avec la clé officielle (221-232). Aucune attestation de build, aucun digest épinglé par version. Un asset remplacé de façon cohérente (compte ou action compromise) devient un paquet signé distribué en `apt upgrade`, y compris pour une vieille release modifiée des mois plus tard.
Correctif : ne signer que l'artefact du job de build courant ou vérifier une provenance liée au commit du tag ; épingler les digests publiés ; refuser tout changement de digest d'une version existante.

### P0-5. Catalogue : confiance transitive automatique vers deb-get, poussée sans revue ni CI
`sync_catalog.sh:14,44-45` clone deb-get en `HEAD` non épinglé ; `sync-catalog.yml` pousse directement sur la branche avec `contents: write`, commit `[skip ci]`, validation seulement syntaxique. Une recette amont compromise redirigeant un nom populaire vers un dépôt attaquant syntaxiquement valide entre dans le catalogue, puis dans le paquet, sans PR ni diff revu — et Debup installera ce `.deb` en root.
Correctif : épingler deb-get par commit, PR au lieu de push, revue humaine obligatoire sur tout changement de mapping `nom → owner/repo`, seuil d'alerte sur le diff.

### P0-6. Aucune racine de confiance authentifiée hors TLS + compte GitHub
Installation documentée `curl …/main/installer.sh | bash` (branche mutable, aucun checksum du script, qui demande ensuite sudo) ; option 2 : SHA-256 de la même release non signée que le `.deb` (`installer.sh:615-622`) ; option 3 : clone `HEAD` sans tag ni signature (694). Compromission du compte/branche ⇒ l'empreinte GPG épinglée dans le script peut être remplacée avec lui, toutes les vérifications internes passent.
Correctif : installeur en asset de release signé, tag+commit épinglés dans la doc, `SHA256SUMS` signé par la clé du dépôt et vérifié en option 2, clone de tag signé en option 3.

---

## P1 — cœur CLI et transactions

1. **Plans sans validation de schéma/provenance à l'apply** (`debup:2344-2360`) : seul « objet JSON avec transaction_id » est vérifié ; `.package` part tel quel vers `apt-get install/purge -y`, aucun re-contrôle protégé/hold à l'apply, `PLAN_DIR` surchargeable par l'environnement (84), créé sans `chmod`, ID = date+PID+3 octets d'aléa. Le fingerprint prouve la cohérence, pas l'origine. Correctif : schéma strict, re-contrôles à l'apply, répertoire root 0700 non surchargeable hors test, ID ≥ 128 bits, écriture 0600 exclusive.
2. **Protection essential fail-open** (`debup:1562-1578`) : `dpkg/status` illisible ou `ROOTFS` trompeur ⇒ ensemble protégé vide, sans erreur ; seuls `Essential/Protected: yes` comptent (ni `apt`, `dpkg`, `debup`, ni init s'ils ne sont pas marqués). Correctif : fail-closed, denylist explicite en plus des champs dpkg.
3. **Plan upgrade `complete:true` mensonger** (`debup:2952-2984`) : échec de fetch GitHub, tag invalide, source malformée ⇒ `continue` silencieux sans alimenter `sub_errors`. Apply partiel non reprenable (dist-upgrade puis sous-plans, arrêt au premier échec, plan coincé en `plan_stale`), `plan --cancel` laisse les sous-plans applicables.
4. **Aucun verrou** : aucun `flock` dans les 4 025 lignes. Read-modify-write de `sources.list` non verrouillé (installs parallèles GUI+CLI ⇒ entrée de suivi perdue), double-apply du même plan, prune concurrent.
5. **Syntaxe APT complète exposée** : aucune validation de nom sur install/pin/unpin. `install 'foo=version-vulnérable'` (downgrade), `install '/tmp/evil.deb'` (contourne validation/checksum), `install 'lib.*'`, suffixes `+`/`-`. Pour un appelant GUI relayant une saisie, c'est une injection de syntaxe.
6. **Hold/pin contourné** hors chemin texte GitHub : ni install APT, ni plan JSON, ni apply ne vérifient `apt-mark showhold`. Et réinstaller depuis un autre repo ne met pas à jour le suivi : les mises à jour continueront d'être cherchées chez l'ancien repo, en silence.
7. **Codes de sortie mensongers en texte** : échec de purge ⇒ exit 0 (3652-3655), échec pin/unpin ⇒ exit 0, annulation en upgrade ni comptée ni propagée, résumé « tout à jour ». L'automation conclut au succès sur échec réel.
8. **Effets de bord privilégiés avant parsing** : sourcing de `config.sh` sans contrôle propriétaire/permissions (peut redéfinir chemins et fonctions), locale dérivée de `LANG` non assaini (`LANG=../../tmp/x` ⇒ source hors répertoire), exigence sudo et création de `/etc/debup` pour `help`/`search`/`stats`, commandes résolues via `PATH` y compris en root.
9. **Simulation élevée et absence de postcondition** : les simulations tournent via sudo alors qu'elles n'en ont pas besoin (le plan exige le privilège qu'il doit différer) ; à l'apply, version finale jamais comparée à `version_to`, historique retombant sur la valeur du plan si la lecture échoue.

## P1 — modules, catalogue, historique

10. **Identité catalogue jamais liée** : les 591 entrées sont en 3 champs, le 4ᵉ champ `expected_package` est vide partout (`curated_db.txt`, `search.sh:35-36`, `package_validation.sh:168`). Le `.deb` installé peut déclarer un autre `Package:` que celui affiché/confirmé sans détection. Même les extras maison (`uraam`, `ulpm`) ont le champ explicitement vide.
11. **Variantes même-repo masquées** : 4 repos en doublon, 9 entrées (espanso-wayland/espanso, veracrypt-console/veracrypt, icy-*) ; déduplication par repo, premier gagnant, variante systématiquement avant la base. `search espanso` ne propose que la variante Wayland.
12. **Historique non protégé** (`history.sh:17-35`) : append root via `tee -a` sans refus de symlink, permissions non imposées (typiquement 644 : inventaire des paquets GitHub lisible par tout utilisateur local). Contraste avec le cache API, exemplaire.
13. **Historique fragile** : id par `wc -l` sans verrou (doublons en concurrence), appends qui se collent si pas de `\n` final, lignes corrompues silencieusement jetées, échecs d'écriture avalés — contrairement à « every transaction appends ».
14. **Doctor/history : fausses assurances** : `dpkg --audit` en échec ⇒ « ok », historique corrompu ⇒ `complete:true`, « no failures », catalogue seulement compté en lignes. Un front-end conclut à un système sain sur données illisibles.
15. **Contrat JSON rompu par les zéros de tête** : `json_number_or_null 007` émet du JSON invalide ; `history show 007` ⇒ aucun objet JSON sur stdout.
16. **Plancher de version fail-open** (`package_validation.sh:59-67`) : tag non convertible en version dpkg ⇒ tout paquet accepté, downgrade silencieux possible, alors que `SECURITY.md` affirme l'inverse.
17. **Token GitHub dans l'argv de curl** (`auth.sh:20-23`, `api_cache.sh:95`) : lisible via `/proc/<pid>/cmdline` par les autres utilisateurs locaux pendant la requête. Correctif : en-tête via `curl --config -`.

## P1 — installeur, packaging, workflows

18. **Actions non épinglées** (tags mutables, dont tierce `softprops/action-gh-release@v2`), permissions workflow excessives (`release-deb.yml:8-12`), `secrets: inherit`, clé GPG et `pages/id-token: write` dans le même job, pas de `persist-credentials: false`.
19. **Clé primaire en CI**, apparemment sans passphrase, pas de sous-clé révocable ; rotation = rupture pour anciens installateurs et clients, aucune double signature possible.
20. **Dépôt APT sans cantonnement** : pas de pinning limitant le dépôt au paquet `debup` (une clé compromise peut proposer n'importe quel paquet), pas de `Valid-Until` (rejeu d'un snapshot signé), déploiement Pages sans test client, base reprepro publiée.
21. **Option 1 non transactionnelle** : keyring+sources écrits avant update/install, aucun rollback en cas d'échec ; `apt purge debup` laisse source et keyring actifs.
22. **Self-update forcé** : `postinst` ré-ajoute `debup|Ruraam/debup` à chaque configure, aucun opt-out durable ; à l'inverse `postrm purge` supprime tout `sources.list`, y compris les entrées de l'utilisateur.
23. **Release sans tests** : `release-deb.yml` ne lance ni suites, ni lintian, ni installation d'essai ; `cp -a debup-pkg` embarque tout, modes non forcés sauf 4 fichiers. Le commit catalogue `[skip ci]` peut partir en release jamais testé.
24. **Sync catalogue** : remplacement des fichiers avant validation complète (trio incohérent si échec), seul garde-fou = catalogue non vide (effondrement silencieux possible), symlinks de recettes suivis, mapping d'identité abandonné en silence si le repo change.
25. **Option 2** : `dpkg-deb -f` sur le fichier avant vérification du checksum, URLs non liées à owner/repo/tag, version acceptée si `>=` tag (un asset 99.0 sous tag v5.0 passe), pas d'anti-downgrade vs installé.
26. **Option 3** : `debup.deb` de sortie écrasé sans confirmation (symlink suivi, surtout en sudo), `chmod` en place de l'arbre source, détection d'arbre local sur simple présence de chemins.
27. **CI à angles morts** : filtres `paths` omettant `curated_extras/arch/desc.txt` et `usr/share/**`, ShellCheck `--severity=error` seulement, gardes par grep de chaînes, binaire installé jamais exécuté dans le job statique.
28. **Packaging** : `/usr/local` réservé à l'admin local et prioritaire dans `PATH`, `Depends` incomplets (`awk`, `gpg`, `dpkg-deb` utilisés non déclarés), `sources.list` non conffile, maintainer fictif, pas de Homepage.
29. **Poison pill** : une vieille release cassée bloque toute publication APT, y compris un correctif de sécurité urgent.

## P1 — tests et documentation

30. **Aucune vraie transaction APT/dpkg testée** : faux `apt-get` qui journalise et sort en 0, `dpkg-query` statique, postinst de fixture jamais exécuté. Le chemin critique promis n'est prouvé que par la validation manuelle.
31. **Mode texte quasi non testé** : recherche interactive, prompts, install/remove/upgrade texte, clean, pin réels, 6 locales — rien, alors que c'est le contrat 4.x de DebAI-Launcher.
32. **Cycle de vie des plans incomplet en tests** : pas de cancel, expiration, plan falsifié, apply rejoué/en échec, concurrence ; le seul cas « stale » change une sortie simulée.
33. **Installeur testé par 2 fonctions extraites** seulement ; les 3 chemins d'installation et l'épinglage GPG n'ont aucun test dans `tests/`.
34. **Redirections `sed` des tests non vérifiées** : si le chemin système change de forme, les tests tournent contre le vrai `/etc/debup` avec un faux `id` root.
35. **Documentation de statut contradictoire** : ARCHITECTURE-V5, ROADMAP-V5, MIGRATION, COMPATIBILITY-MATRIX, TRANSACTIONS, TEST-MATRIX décrivent encore une 5.0 future/lecture seule, contredites par le code livré. Un consommateur ne sait pas quel document fait foi.
36. **Contrat JSON auto-contradictoire** : « exactement un objet » vs NDJSON de stage ; commandes livrées absentes du tableau (`config`, `plan --cancel`, `undo --apply`) ; formes d'erreur variables non signalées comme choix de schéma.
37. **Validation matérielle sans provenance** : checklist entièrement décochée mais verdict « accepted », aucun SHA/hash/log, « identical backend exp5/exp6 » invérifiable, arithmétique catalogue 319+9+260 = 588 ≠ 591.
38. **Catalogue surpromis** : « 591 entries with descriptions, categories and architectures » vs 589 descriptions, 331 architectures déclarées, catégories dérivées par heuristique dans le code ; le « 591 » exact dans 3 README est fragile dès la prochaine synchro.

## P2 (sélection)

- Flags globaux avalés partout (`search --json`, `token --dry-run`), pas de `--`, arguments surnuméraires ignorés en silence.
- `info`/`inspect` sans validation de repo (traversée d'endpoint API), URL d'asset acceptée de tout hôte https en install texte.
- Signaux : TERM ⇒ 130 au lieu de 143, pas de HUP, pas de message de reprise dpkg après Ctrl-C.
- `clean` sur chemin d'environnement sans validation canonique ni refus de symlink.
- Token documenté en argv (`dbp token <PAT>`) malgré le prompt masqué.
- Injection terminal : `echo -e`/`printf %b` sur données distantes, historique texte non filtré (ANSI).
- `config.sh` écrit en 0600 root puis illisible en non-root : `config set` « réussit » mais la valeur retombe au lancement suivant.
- Cache API : paire corps/ETag non atomique (304 servant un corps périmé), clé sans identité d'auth, scratch prévisibles suivant les symlinks, pas de borne de taille (API et `.deb`), encodages `%2e%2e%2f` non rejetés.
- Validation : URL d'asset non liée au repo, `apt_plan_has_removals` fail-open sur plan vide, checksum « hash nu unique » accepté pour n'importe quel nom, manifestes CRLF rejetés, pas de fsync.
- Undo sur entrée périmée sans contrôle de dérive (version installée jamais confrontée), journal non authentifié orientant l'undo.
- Doctor non read-only (réseau + prune) contrairement au design, faux FAIL sur sources commentées, `warn` ⇒ exit 0 + `complete:true`.
- Historique chargé en entier à chaque lecture, pas de rotation fournie.
- `json_string` dégrade en `null` en silence si jq échoue ; `auth.sh` ne vérifie ni permissions ni symlink du token à la lecture.
- Assertions tautologiques dans les tests, tests par grep de code source, mocks curl ignorant en-têtes/auth/proto, rejets d'arguments indifférenciés.
- Duplication debup/dbp et catalogues : parité gardée par test pour les binaires, aucun test de parité pour catalogues/complétions/locales dans `tests/` (la CI compare les copies du catalogue).
- `test_package_validation.sh` dépend de l'umask ambiant (constaté en exécution réelle).
- Guides trilingues synchrones mais périmés ensemble (pas de history/doctor/undo/JSON, mauvais chemin de locales).
- Confiance catalogue non documentée : 591 repos tiers sans épinglage, renommage/transfert GitHub changeant silencieusement la cible.

## Ce qui est solide — à conserver

- Quoting général sans `eval`, `jq --arg` systématique, sélection d'asset unique, checksum fail-closed avec refus d'ambiguïté, refus de downgrade et hold sur le chemin GitHub texte, simulation + refus de removals + `--no-remove`.
- Plans JSON : fingerprint de simulation revérifié, SHA-256 du `.deb` stagé revérifié, expiration 24 h, ID validé avant accès fichier, remove protégé direct et transitif avec noms des victimes — le modèle à généraliser.
- Cache API fail-closed exemplaire (jamais de stale sur erreur, ETag validé, 404 distingué, proto https épinglé, répertoire 0700 vérifié, publication par rename).
- Installeur : empreinte GPG épinglée vérifiée avant écriture, `signed-by` scopé, ambiguïtés rejetées, téléchargements disciplinés ; sync catalogue sans jamais sourcer les recettes.
- Locales : 6 langues × 150 clés, parité et placeholders cohérents. Catalogue : format régulier, copies identiques, aucun orphelin.
- Tests : densité de cas négatifs réelle, fixtures `.deb` construites pour de vrai, suite JSON d'intégration substantielle.
- Honnêteté documentaire sur les limites du checksum et l'absence de sandbox.

## Ordre de correction suggéré

1. **Lot A — fermer les P0 directs** : remove texte via le moteur JSON, garde `--dry-run` sur apply/config, autoremove aligné sur le plan. Petit, testable, supprime le risque destructif immédiat.
2. **Lot B — frontières de confiance** : validation des noms partout, schéma de plan strict + re-contrôles à l'apply, protection fail-closed, hold centralisé, verrous, codes de sortie, démarrage sans privilège.
3. **Lot C — identité et traçabilité** : 4ᵉ champ catalogue peuplé/vérifié, variantes exposées, historique 0600 verrouillé, doctor/history honnêtes (`complete:false` sur données partielles), token hors argv, plancher de version fail-closed.
4. **Lot D — chaîne d'approvisionnement** : catalogue en PR avec revue des mappings, signature limitée aux artefacts prouvés, actions épinglées par SHA, permissions par job, pinning APT + `Valid-Until`, tests dans la release.
5. **Lot E — clôture documentaire et tests** : statut par document, contrat JSON exact, provenance de validation, vraie transaction en conteneur, tests du mode texte et du cycle de vie des plans.

Chaque lot reste à valider par Rom avant transmission à SubQ ; rien n'a été créé sur GitHub.
