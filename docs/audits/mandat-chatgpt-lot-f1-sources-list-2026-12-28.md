# Mandat ChatGPT — Debup lot F1 : format `sources.list` d'origine

Préparé par Muse le 2026-12-28, sur décision de Rom. Audit source : `docs/audits/audit-debup-2026-12-28.md` (branche `docs/audits-muse`), corrigé par l'arbitrage ci-dessous.

## Arbitrage de Rom (remplace la recommandation initiale de l'audit)

- On garde le `sources.list` d'origine : format canonique unique `package|owner/repo`, deux champs, comme depuis le début.
- Pas de troisième champ architecture : Debup filtre déjà les architectures à la sélection d'asset (`get_arch_regex`, `filter_compatible_debs`, validation des métadonnées du `.deb`). Le suffixe `|arm64` écrit par le port ZYQ est redondant et c'est lui qui casse le suivi.
- C'est donc le port ZYQ qui s'aligne sur le format Bash, pas l'inverse.

## État de départ vérifié

- Dépôt `Ruraam/debup`, `main` à `08e6c5b` (2026-12-25). Aucune issue ouverte, aucune PR ouverte.
- Cause prouvée au code et sur l'appareil de Rom (S24+) : `zyq/debup.zyq` `upsert_source` écrit `"{pkg}|{repo}|{arch}"` ; les lecteurs Bash (`IFS='|' read -r pkg repo`) collent `|arm64` au dépôt, l'appel GitHub est rejeté (`verification_failed`), le doctor déclare les lignes malformées (`NF != 2`), et la liste texte affiche « active » sans vérifier. Trois paquets suivis non vérifiés depuis 3 jours.

## Périmètre du lot F1 (rien d'autre)

1. **Port ZYQ aligné** : `upsert_source` écrit `package|owner/repo` uniquement ; `read_sources` ne produit plus de champ archi. Aucun autre comportement du port ne change dans ce lot.
2. **Lecture tolérante de l'existant** : les lignes héritées `package|owner/repo|arch` déjà présentes sur les appareils (cas réel de Rom) sont lues comme `package|owner/repo` par les deux moteurs, sans perdre le suivi ; le doctor les signale comme suffixe hérité à normaliser, pas comme échec bloquant ; la prochaine écriture du fichier les réécrit au format canonique. Toute autre forme reste refusée nommément, comme aujourd'hui.
3. **Un seul parseur Bash** pour `sources.list`, utilisé par tous les lecteurs actuels (list/updates JSON, upgrade texte et JSON, remove, config, stats, doctor) au lieu des `IFS='|' read` dupliqués. Validation inchangée par ailleurs : nom de paquet et slug `owner/repo` validés comme aujourd'hui.
4. **Liste texte honnête** : une ligne invalide s'affiche invalide ; plus de « active » sans vérification du format.
5. **Tests** : régression exacte du cas Rom (lignes `|arm64` héritées → `list --json` vérifie les bons dépôts, doctor non bloquant, normalisation à l'écriture) ; fixture croisée : un `sources.list` écrit par le port ZYQ est lu par Bash et inversement ; suite complète existante verte, compteurs rapportés avec les sautés.
6. **Documentation** : format canonique déclaré là où l'état est décrit (architecture/JSON-API selon l'endroit juste), inventaire `docs/DOCUMENT-STATUS.md` remis à jour pour les documents touchés.

## Interdits

- Aucun changement de format canonique, aucun troisième champ, aucune migration silencieuse destructive du fichier existant.
- Aucun changement au contrat JSON schéma 1, aux plans transactionnels, au catalogue, à l'installeur, aux workflows de release.
- Lots F2 (frontière du port ZYQ) et F3 (ambiguïté d'asset hors catalogue) hors périmètre : ne pas les entamer.
- Aucune fusion, aucun tag, aucune release sans validation distincte de Rom. PR en brouillon, CI verte, rapport honnête (tests réels, compteurs, limites).
- Parité `debup`/`dbp` maintenue et vérifiée.

## Rapport attendu

Branche et tête exactes, fichiers touchés, compteurs de tests avant/après (dont sautés), preuve de la fixture croisée et du cas hérité `|arm64`, état CI job par job, limitations restantes. Muse contre-vérifie avant toute recommandation de fusion à Rom.
