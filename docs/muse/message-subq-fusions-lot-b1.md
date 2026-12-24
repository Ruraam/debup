SubQ, lot B1 Debup validé pour fusion par Rom, dans l'ordre #15 -> #16 -> #17 -> #18.

État vérifié par Muse sur GitHub le 2026-12-21 avant validation :
- #15 b1-1-validate-targets, head 9b3f65c5a52d, base main 9972303eaa60, draft, CI 9/9 verte.
- #16 b1-2-protected-fail-closed, head dabf0651607c, base branche #15, draft, CI 9/9 verte.
- #17 b1-3-plan-schema-provenance, head a69cdb5b6fcc, base branche #16, draft, CI 9/9 verte.
- #18 b1-4-hold-and-tracking, head 2873ea77ff82, base branche #17, draft, CI 9/9 verte.
Si un head a changé depuis, arrête-toi et rapporte avant de fusionner : la validation porte sur ces quatre états. L'ambiguïté documentée foo/stable traité comme slug GitHub valide est acceptée telle quelle, ce n'est pas un motif d'arrêt.

Procédure, une PR à la fois, sans paralléliser :
1. #15 : passe-la de draft à prête, fusionne dans main en merge commit (pas de squash, pour préserver l'ancêtre commun de la pile). Retest de main résultant : 8 suites de tests (umask 022), 0 échec, 0 sauté, parité debup/dbp, CI de main verte. Annonce le commit de main et les compteurs.
2. #16, puis #17, puis #18, chacune à son tour : retargete la base sur le nouveau main (rebase seulement si GitHub l'exige ; aucun changement de contenu sans le signaler), attends la CI complète verte sur la PR retargetée, passe-la en prête, fusionne en merge commit, retest de main comme ci-dessus.
3. Supprime chaque branche fusionnée après sa fusion.

Conditions d'arrêt : conflit, CI rouge, compteur de tests en baisse, parité debup/dbp rompue, ou nécessité de modifier le contenu d'une PR au-delà d'un rebase mécanique. Dans ces cas, arrête la séquence, ne fusionne pas la suite, et rapporte l'état exact (quelle PR, quel commit de main, quelle erreur). Aucune correction opportuniste, aucun sujet de la tranche B2 ni des lots C à E, pas de release, pas de tag.

Rapport final : commit de main après chaque fusion, compteurs de tests et CI à chaque étape, état des quatre PR et des branches. Le lot B1 n'est déclaré fermé qu'après la fusion de #18 et le retest final de main vert.
