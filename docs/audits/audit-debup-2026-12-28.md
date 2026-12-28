# Audit Debup — 2026-12-28

## Périmètre lu

- Dépôt `Ruraam/debup`, branche `main` à `08e6c5b` (2026-12-25, « Docs: add Zyq port benchmark »).
- Aucune issue ouverte, aucune PR ouverte au moment de l'audit.
- Lecture statique du code Bash (`debup-pkg/usr/local/bin/debup`, parité `dbp` vérifiée identique), des helpers `share/debup/*.sh`, du port `zyq/debup.zyq` (1 581 lignes), des workflows, du catalogue et de la documentation.
- Preuve matérielle relayée par Rom le 2026-12-28 (S24+, DebAI-Launcher) : `dbp --json list` rapporte 3 paquets suivis en `verification_failed` (« GitHub API endpoint contains unsupported characters »), `dbp --json doctor` rapporte `sources_list: fail, 3 malformed line(s)`, vérification Debup en échec depuis 3 jours dans l'interface.
- Tests non ré-exécutés localement dans cet audit : le verdict repose sur le code lu, la preuve appareil de Rom et l'historique CI connu (audit A→E clos le 2026-12-22 sur `2119bab`, 19/19 suites sous umask 022 et 077). Aucune affirmation ci-dessous ne prétend le contraire.

## Verdict en une phrase

Le moteur Bash audité A→E tient toujours, mais le port ZYQ poussé sur `main` le 2026-12-25 (`56001a9`) partage les fichiers d'état de Debup sans partager leur format : c'est lui qui a cassé le suivi des 3 paquets de Rom, en silence, pendant 3 jours. La qualification 5.1.0 ne peut pas porter sur `main` en l'état ; un lot correctif court la débloque.

## Constat principal (P0) — `sources.list` : deux formats, un seul fichier

- Le format Bash historique est `package|owner/repo` (2 champs). Le doctor l'impose explicitement : `NF != 2` = ligne malformée (`debup-pkg/usr/local/share/debup/history.sh`, contrôle `sources_list`).
- Le port ZYQ écrit un troisième champ architecture : `upsert_source` produit `"{pkg}|{repo}|{arch}"` (`zyq/debup.zyq:405-411`), et son `read_sources` relit `pkg`, `repo`, `arch` (`zyq/debup.zyq:386-399`). D'où les lignes `…|Ruraam/ulpm|arm64` sur l'appareil de Rom.
- Côté Bash, tous les lecteurs font `IFS='|' read -r pkg repo` : le reste de la ligne, `Ruraam/ulpm|arm64`, tombe entier dans `repo`. Conséquences observées et confirmées au code :
  - `list --json` et `updates --json` appellent `repos/Ruraam/ulpm|arm64/releases/latest` ; le garde d'endpoint rejette le `|` → `verification_failed`, `complete:false` (`debup:2393-2444`, `debup:2490-2519`, `api_cache.sh:40`).
  - `doctor` déclare les lignes malformées (`history.sh`, `NF != 2`).
  - Le plan d'upgrade JSON valide le slug et refuse : `malformed sources entry` (`debup:3814-3822`).
  - La liste texte affiche « active » sans rien vérifier (`debup:5052-5067`) : fausse assurance, c'est elle qui a masqué la panne 3 jours.
- Aucun test ne couvre le format à 3 champs, ni côté Bash ni côté ZYQ ; aucun document ne déclare le format de `sources.list` comme contrat entre implémentations, alors que les deux partagent `/etc/debup/sources.list`, l'historique et les plans.

### Correction recommandée

1. Déclarer le format canonique unique : `package|owner/repo[|arch]`, troisième champ optionnel et validé comme architecture Debian (`arm64`, `amd64`, `all`, …). L'architecture suivie est une information utile (désambiguïsation d'asset), la jeter serait régresser.
2. Un seul parseur Bash partagé par tous les lecteurs (aujourd'hui une dizaine de `IFS='|' read` dupliqués : list/updates JSON, upgrade texte et JSON, remove, config, stats…), qui sépare et valide les trois champs et refuse nommément le reste.
3. Doctor aligné sur le même parseur ; liste texte honnête (une ligne invalide s'affiche invalide, pas « active »).
4. Fixture de compatibilité croisée dans la suite : un `sources.list` écrit par le port ZYQ doit être lu par Bash et inversement, testé en CI.
5. Migration des fichiers existants : aucune réécriture silencieuse ; les lignes à 3 champs valides deviennent simplement lisibles.

Contournement immédiat possible sur l'appareil, sans correctif : retirer le suffixe `|arm64` des 3 lignes. À ne faire que sur décision de Rom, car cela perd l'architecture suivie et ne corrige pas la cause.

## P1 — Le port ZYQ est hors des garanties, mais dans le chemin de production

- Aucun workflow CI ne compile ni ne teste `zyq/debup.zyq` (4 workflows : apt-repo, installer-validation, release-deb, sync-catalog ; aucun ne mentionne zyq). Aucun test du port dans `tests/`.
- Son JSON revendique `SCHEMA = 1` mais diverge du contrat schéma 1 testé côté Bash : `doctor` émet `{ok, issues, tracked}` au lieu des `checks[]` du contrat ; `stats` et `history` ont leurs propres formes. Un consommateur comme DebAI-Launcher ne peut pas brancher les deux implémentations sur la même API.
- Son `doctor` texte affiche les problèmes puis retourne `0` (`zyq/debup.zyq`, fin de `cmd_doctor`) : un script qui teste le code de sortie conclura que tout va bien.
- Le README le présente comme expérimental, mais propose `sudo zyq install … --allow-all` et le port écrit dans les mêmes chemins système que le Debup Bash (`/etc/debup`, `/var/lib/debup`) : expérimental en étiquette, production en effets.
- Ses propres limites sont honnêtement dites dans `zyq/README.md` (transactions planifiées, catalogue complet, prompts TTY, sandboxing/signatures simplifiés) ; le problème n'est pas le port, c'est l'absence de frontière d'état et de porte de parité.

### Correction recommandée

Choisir, par décision de Rom, l'une des deux voies — pas les deux à moitié :

- **Voie A (recommandée à court terme)** : le port reste expérimental et isolé : répertoire d'état distinct (ou variable d'environnement obligatoire), étiquette claire dans l'aide, aucun partage de `sources.list` tant que le format canonique et la fixture croisée n'existent pas.
- **Voie B** : le port devient un second moteur officiel : suite de parité JSON contre `docs/json-contract.json`, tests du format d'état partagé, CI qui exécute le port, codes de sortie conformes. C'est le chantier « Debup en ZYQ » complet, à traiter comme un lot propre, pas en passant.

## P1 — Choix d'asset silencieux hors catalogue

- Pour un dépôt catalogue, `select_variant_deb_asset` refuse proprement l'ambiguïté (`variant_asset_ambiguous`, `search.sh:206-285`) : c'est le comportement durci des lots B/C.
- Hors catalogue, `inspect` (texte `debup:630-631`, JSON `debup:4188-4189`) prend le premier asset compatible, ou le premier contenant `debian`/`ubuntu` selon `DISTRO_PREF`. Sur Ubuntu arm64, un `.deb` Debian `_arm64` et un `.deb` Termux `_aarch64` sont tous deux « compatibles » et aucun ne contient `ubuntu` : le choix devient l'ordre de l'API GitHub. C'est le risque déjà signalé le 2026-12-22, toujours ouvert.
- Correction : même règle partout — si plusieurs assets compatibles restent après préférence distro unique, refuser en nommant les candidats (ou exiger un choix explicite), jamais `head -n1`.

## P2 — Documentation et état du dépôt

- `docs/DOCUMENT-STATUS.md` et les README déclarent « current, debup 5.0.0, commit `49e465e` » alors que `main` est à `08e6c5b` avec un port ZYQ entier non inventorié : l'inventaire de statut, créé au lot E précisément pour éviter cela, est déjà périmé. `zyq/README.md` n'y figure pas et cite encore l'ancien dépôt `Uraam/debup`.
- Le catalogue a grandi : 729 entrées (contre 591 à l'audit A→E), `expected_package` rempli 729/729, parité racine/paquet vérifiée. C'est un progrès réel de la synchro hebdomadaire ; en contrepartie, la revue des changements d'identité (garde-fou du lot D) devient le point de vigilance, pas le remplissage.
- Version toujours `5.0.0` partout (paquet, installeur épinglé `v5.0.0`, port `5.0.0-zyq`) : cohérent tant qu'aucune release n'est décidée, mais la qualification 5.1.0 en attente porterait aujourd'hui sur une base différente de celle auditée (`2119bab` → `08e6c5b`, dont un moteur entier non testé).

## Ce qui tient toujours (crédit, avec la même précision)

- Parité `debup`/`dbp` exacte, catalogue racine/paquet identique.
- Les durcissements A→E sont toujours dans le code lu : plans transactionnels validés, protection fail-closed, priorité APT avec sélection explicite `apt:`/`catalog:` sans repli silencieux, token hors argv, historique protégé, installeur épinglé sur release, actions épinglées par SHA, synchro catalogue par PR.
- Le garde d'endpoint GitHub a fait son travail : il a refusé l'appel malformé au lieu d'envoyer n'importe quoi. La panne est un format d'état, pas une faille de confiance.
- Le benchmark ZYQ du README est honnête, y compris là où Bash gagne (`search`).

## Ce qu'on peut faire — lot proposé, dans l'ordre

**Lot F1 « format d'état unique » (court, débloque tout le reste)**
1. Format canonique `package|owner/repo[|arch]` documenté (JSON-API/ARCHITECTURE + inventaire de statut).
2. Parseur Bash unique, doctor et liste texte alignés, refus nommés.
3. Fixture croisée Bash↔ZYQ en CI ; le port ZYQ lit/écrit le même format (déjà le cas) et ses tests le prouvent.
4. Test de régression exact du cas Rom : 3 lignes `|arm64` → `list --json` vérifie les bons dépôts, doctor vert.

**Lot F2 « frontière du port ZYQ »** : voie A ou B ci-dessus, selon arbitrage de Rom. En voie A, c'est petit ; en voie B, c'est un chantier.

**Lot F3 « ambiguïté d'asset »** : refus nommé hors catalogue, test Ubuntu arm64 `_arm64` contre `_aarch64`.

**Ensuite seulement** : qualification 5.1.0 sur la base corrigée, avec sa décision séparée habituelle (tag, release, installeur épinglé mis à jour, preuve D4 réelle à la release).

Aucun de ces lots n'est lancé par cet audit ; chacun attend le GO de Rom, et l'exécutant désigné pour le code et la CI est ChatGPT, Muse gardant architecture et vérification.

## Correction du 2026-12-28 — arbitrage de Rom sur le format

Rom a arbitré contre la recommandation initiale ci-dessus : on garde le `sources.list` d'origine, format canonique `package|owner/repo` à deux champs, sans troisième champ architecture — Debup filtre déjà les architectures à la sélection d'asset (`get_arch_regex`, `filter_compatible_debs`). C'est le port ZYQ qui s'aligne sur le format Bash. Le lot F1 est donc redéfini : écriture ZYQ au format d'origine, lecture tolérante des lignes héritées `|arch` déjà présentes sur les appareils (suivi préservé, normalisation à la prochaine écriture, doctor non bloquant), parseur Bash unique, liste texte honnête, fixture croisée Bash↔ZYQ. Mandat : `docs/audits/mandat-chatgpt-lot-f1-sources-list-2026-12-28.md`.
