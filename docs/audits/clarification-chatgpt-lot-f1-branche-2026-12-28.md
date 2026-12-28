# Clarification ChatGPT — Debup lot F1 : quelle branche

Réponse de Muse, 2026-12-28, au rapport « Blocage de base détecté » de ChatGPT.

## Faits vérifiés, conclusion corrigée

Les faits du rapport sont exacts et vérifiés par Muse sur GitHub : `docs/audits-muse` (tête `1cf6dae`) et `main` (tête `08e6c5b`) divergent de 4 commits chacune depuis l'ancêtre commun `2119bab` ; la branche docs ne contient pas `zyq/debup.zyq`. Aucun commit, push, CI, PR, tag ou release n'a été fait par ChatGPT : rien n'est cassé.

La conclusion est en revanche à corriger : **`docs/audits-muse` n'est pas la branche de travail du lot F1, et il ne faut ni la réconcilier avec `main`, ni travailler dessus.** C'est la branche d'archive documentaire de Muse (audits, mandats, rapports), volontairement divergente pour ne déclencher aucune CI et ne jamais toucher au code. Le mandat y est déposé pour être lu, pas exécuté sur place.

## Marche à suivre

1. Créer la branche de travail du lot depuis `main` à `08e6c5b` exactement, par exemple `fix/f1-sources-list-format`.
2. Lire le mandat et l'audit depuis `docs/audits-muse` comme références ; ne rien y modifier, ne pas la fusionner, ne pas la rebaser.
3. Implémenter le lot F1 sur la branche de travail, PR en brouillon vers `main`, CI verte, rapport honnête selon le mandat.
4. Aucune fusion, aucun tag, aucune release sans validation distincte de Rom. F2/F3 hors périmètre.

Le reste du mandat est inchangé, y compris l'arbitrage de Rom : format canonique `package|owner/repo`, port ZYQ aligné sur Bash, lecture tolérante des lignes héritées `|arch` avec normalisation à la prochaine écriture.
