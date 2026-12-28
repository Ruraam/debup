# Mandat ChatGPT — Debup release 5.0.1 (2026-12-28)

## Décision de Rom

Release patch **5.0.1** autorisée le 2026-12-28, après fusion du lot F1
(PR #39, merge `5f89c59` sur `main`). Ce n'est pas la qualification 5.1.0,
qui reste une décision séparée. F2 (frontière du port ZYQ) et F3 (ambiguïté
d'asset hors catalogue) restent hors périmètre et ouverts.

## Objectif

Publier Debup 5.0.1 : le correctif F1 du format `sources.list`
(`package|owner/repo`, lecture tolérante des lignes héritées `|arch`,
normalisation à l'écriture, parseur partagé, port ZYQ aligné), avec des
assets de release vérifiés et un installeur épinglé prouvé sur la vraie
release (première preuve réelle du garde-fou D4).

## Étapes, dans l'ordre

1. **CI de `main` verte d'abord.** Vérifier le run `installer-validation`
   sur le merge `5f89c59`. Rouge ou absent : arrêt et rapport, aucun tag.
2. **Bump de version complet.** Rechercher toutes les occurrences de
   `5.0.0` et `v5.0.0` dans le dépôt (paquet, installeur épinglé, port ZYQ
   `5.0.0-zyq`, README, docs de statut, tests) et les passer en `5.0.1` /
   `v5.0.1` / `5.0.1-zyq` selon le contexte. Lister dans le rapport chaque
   fichier touché. Aucune occurrence oubliée, aucune inventée.
3. **Branche de travail depuis `main`**, PR brouillon, CI verte complète,
   compteurs de tests exécutés/sautés depuis les logs. Parité
   `debup`/`dbp` maintenue. Assertions de test relues contre les
   comportements réels avant le premier push — pas de découverte une par
   run comme sur F1.
4. **Arrêt avant fusion** : rapport à Rom, fusion du bump uniquement sur
   son GO distinct.
5. Après fusion et CI de `main` verte : **tag `v5.0.1`** sur le commit de
   fusion, workflow de release, puis vérification des assets publiés
   (`.deb`, `installer.sh`, `installer.sh.sha256`) : noms, tailles,
   SHA-256 recalculés, installeur épinglé sur `v5.0.1`.
6. **Notes de release honnêtes** : correctif F1 décrit, port ZYQ toujours
   expérimental, F2/F3 ouverts, aucune promesse de qualification 5.1.0.

## Interdits

- Aucun changement de code hors bump de version et documentation de statut.
- Aucune fusion, aucun tag, aucune release sans le GO distinct de Rom à
  l'étape 4, puis confirmation avant le tag.
- Aucun push en rafale : un commit groupé, un run, verdict complet.
- Ne pas toucher à `docs/audits-muse` (archive documentaire de Muse).

## Rapport attendu

CI de `main` sur `5f89c59`, liste des occurrences de version bumpées,
PR brouillon et son run complet job par job avec compteurs, limitations.
Arrêt à l'étape 4 en attente du GO de fusion de Rom.
