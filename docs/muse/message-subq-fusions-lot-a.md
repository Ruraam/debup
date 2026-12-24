SubQ, lot A Debup validé pour fusion par Rom, dans l'ordre #12 -> #13 -> #14.

État vérifié par Muse sur GitHub le 2026-12-20 avant validation :
- #12 fix/a1-dry-run-never-applies, head fe3ce9937c66, base main f72488bc2ad9, draft, CI 9/9 verte.
- #13 fix/a2-remove-apply-exact-plan, head 55da8b02ffcb, base branche A1, draft, CI 9/9 verte.
- #14 fix/a3-remove-text-guards, head 4d299fe5076c, base branche A2, draft, CI 9/9 verte.
Si un head a changé depuis, arrête-toi et rapporte avant de fusionner : la validation porte sur ces trois états.

Procédure, une PR à la fois, sans paralléliser :
1. #12 : passe-la de draft à prête, fusionne dans main en merge commit (pas de squash, pour préserver l'ancêtre commun de la pile). Retest de main résultant : 8 suites de tests (umask 022, comme ta baseline), 0 échec, 0 sauté, parité debup/dbp, CI de main verte. Annonce le commit de main et les compteurs.
2. #13 : retargete la base sur le nouveau main (rebase seulement si GitHub l'exige ; aucun changement de contenu sans le signaler). Attends la CI complète verte sur la PR retargetée, passe-la en prête, fusionne en merge commit, retest de main comme ci-dessus.
3. #14 : même procédure que #13.
4. Supprime chaque branche fusionnée après sa fusion.

Conditions d'arrêt : conflit, CI rouge, compteur de tests en baisse, parité debup/dbp rompue, ou nécessité de modifier le contenu d'une PR au-delà d'un rebase mécanique. Dans ces cas, arrête la séquence, ne fusionne pas la suite, et rapporte l'état exact (quelle PR, quel commit de main, quelle erreur). Aucune correction opportuniste, aucun sujet des lots B à E, pas de release, pas de tag.

Rapport final : commit de main après chaque fusion, compteurs de tests et CI à chaque étape, état des trois PR et des branches. Les trois P0 directs du lot A ne sont déclarés fermés qu'après la fusion de #14 et le retest final de main vert.
