SubQ, tranche B2 Debup validée pour fusion par Rom, dans l'ordre #19 -> #20 -> #21 -> #22 -> #23.

État vérifié par Muse sur GitHub le 2026-12-21 : main à 6c8ebe6e0f73, pile en brouillon sur cette base, têtes figées #19 28c6aa0179a7, #20 24202f1d80b1, #21 10bb1ed18e42, #22 c3fff3b93f89, #23 685b24fba85f, CI 9/9 verte sur les cinq PR, parité debup/dbp vérifiée, plus aucune occurrence de id -ru dans le monolithe.

Procédure, une PR à la fois :
1. Sors la PR du brouillon, retarget-la sur main si ce n'est pas déjà le cas, sans rebase ni changement de contenu. Si une tête a bougé depuis les valeurs ci-dessus, arrête-toi et rapporte.
2. Fusionne avec un merge commit, sans squash.
3. Après chaque fusion : relance les 8 suites sur le nouveau main (umask 022), vérifie la parité debup/dbp, attends la CI complète de main verte avant de passer à la suivante.
4. Supprime la branche fusionnée.
5. Si un conflit, une CI rouge ou un écart de contenu apparaît à une étape, arrête la séquence et rapporte l'état exact : ce qui est fusionné, ce qui reste, la cause.

Le commit catalogue 6c8ebe6 fait partie de la base : ne le revert pas, ne le modifie pas. Aucune release, aucun tag. Rapport final : commits de fusion successifs, main final, compteurs de tests et CI à chaque étape, branches supprimées, limitations restantes (dont le P2 umask, toujours hors périmètre).
