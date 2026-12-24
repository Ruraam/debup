SubQ, lot A Debup « P0 directs », issu de l'audit complet du 2026-12-20 (rapport : audit-debup-2026-12-20.md).

Contexte et point de départ figé : main à f72488bc2ad91723439f3dcb40e65639b54efd5d (Debup 5.0.0, 2026-12-16), aucune issue ni PR ouverte. Baseline vérifiée par Muse : les 8 fichiers de tests passent (test_package_validation.sh exige un umask standard, 022 ; sous umask restrictif il échoue sur les permissions du répertoire de contrôle .deb — c'est un constat P2 hors de ce lot, ne le corrige pas ici, mais annonce l'umask de tes runs). Confirme ce point de départ dans ton premier rapport : commit, résultat des 8 suites, CI.

Périmètre strict : les trois P0 directs ci-dessous, rien d'autre. Une PR par P0, dans l'ordre A1 -> A2 -> A3. Chaque PR : reproduction du défaut avant correctif (test qui échoue sur main actuel), correctif minimal, tests d'acceptation, parité debup/dbp maintenue à l'octet près, tout nouveau message utilisateur via les clés de locales (existantes ou ajoutées dans les 6 langues). Tu prépares les PR et tu t'arrêtes : aucune fusion sans validation explicite de Rom. Après chaque fusion validée, retest de main avant la PR suivante.

A1 — --dry-run ne doit jamais appliquer (P0-2)
Constat : DRY_RUN n'est testé ni dans les apply JSON (debup_tx_apply_* , ~2584-3150) ni dans debup_config_cmd/debup_config_json_cmd (~3332-3394). Aujourd'hui `debup --json --dry-run install --apply <id>` installe réellement ; idem remove/upgrade ; `debup --dry-run config set probe_concurrency 8` écrit la configuration.
Exigé :
- Les trois apply JSON (install, remove, upgrade) en --dry-run : aucune mutation (ni APT/dpkg, ni sources.list, ni historique, ni suppression du plan). Le plan est chargé en lecture seule pour valider l'id (id introuvable = erreur plan_not_found, exit non nul) ; pas de re-simulation APT. Enveloppe JSON schéma 1 avec applied:false et un marqueur explicite du dry-run, exit 0 si le plan existe. Le plan reste applicable ensuite pour de vrai.
- config set en --dry-run, texte et JSON : valeur validée comme aujourd'hui (1-16, sinon erreur d'usage), aucune écriture, applied:false en JSON, message clair en texte.
- Le comportement dry-run existant des autres commandes ne change pas.
Acceptation : tests prouvant, pour chaque apply et config set, qu'en dry-run le journal des commandes mockées est vide, le fichier plan existe toujours après, l'historique et la configuration sont inchangés ; et qu'un apply réel du même plan fonctionne après le dry-run.

A2 — L'apply remove JSON applique exactement le plan approuvé (P0-3)
Constat : le plan simule `apt-get --simulate purge -y --auto-remove <pkg>` (~2781) et publie removals ; l'apply exécute `purge -y` sans --auto-remove (~2848) puis un `apt-get autoremove --purge -y` libre, hors fingerprint, sans contrôle protégé, erreurs avalées, succès rapporté (~2868).
Exigé :
- L'apply exécute exactement la commande simulée : purge -y --auto-remove <pkg>. Suppression de l'autoremove libre séparé.
- Aucun autre changement au cycle plan/apply remove (fingerprint, plan_stale, désinscription, historique) dans ce lot.
Acceptation : test avec un orphelin auto-installé étranger à la cible présent avant l'apply : il survit ; le journal APT montre une seule purge avec --auto-remove et aucun autoremove autonome ; removals du plan == ensemble purgé dans le mock.

A3 — remove texte passe par les mêmes garde-fous que le JSON (P0-1)
Constat : debup_remove (~3579-3656) ne valide pas le nom, ne charge pas l'ensemble protégé, ne simule pas, purge -y codé en dur, confirmation ne nommant que le paquet demandé, autoremove --purge systématique. `debup remove 'lib.*' -y` est une regex APT ; supprimer une bibliothèque dont dépend le bureau purge le bureau sans liste. Le chemin JSON refuse déjà cela (~2773-2796) : réutilise sa logique, ne crée pas un second moteur divergent.
Exigé, dans cet ordre, avant toute purge :
1. Validation du nom avec la regex déjà utilisée dans le code : ^[a-z0-9][a-z0-9+.-]*$ (pas de suffixe d'architecture dans ce lot). Nom invalide = refus, exit non nul, aucun appel APT.
2. Paquet non installé = refus explicite, comme le JSON (not_installed).
3. Ensemble protégé chargé (debup_json_load_protected) ; cible protégée = refus nommant le paquet.
4. Simulation apt-get --simulate purge -y --auto-remove <pkg> ; échec de simulation = refus, aucune purge.
5. Si la simulation retire un paquet protégé, directement ou transitivement = refus nommant les victimes, comme le JSON.
6. Sinon, la liste complète des removals simulés est affichée avant confirmation, y compris avec --yes (affichage seulement, pas de prompt). Sans --yes, la confirmation porte sur cette liste, pas seulement sur le paquet demandé. Annulation = exit 3, comme aujourd'hui.
7. Application = exactement la commande simulée (purge -y --auto-remove). Suppression de l'autoremove libre systématique du chemin texte.
8. --dry-run texte : simulation et affichage de la liste, aucune purge, aucune désinscription, aucun historique.
9. Échec de purge = exit non nul (aujourd'hui exit 0) ; succès, désinscription et historique inchangés par ailleurs.
Acceptation : tests mockés prouvant chaque refus (regex 'lib.*', nom commençant par '-', cible protégée, victime protégée transitive, non installé, simulation en échec) sans aucun appel purge dans le journal ; confirmation listant toutes les removals ; --yes purgeant exactement la liste simulée ; orphelin étranger survivant ; dry-run sans mutation ; échec purge en exit non nul.

Hors périmètre, à ne pas toucher dans ce lot : schéma/provenance des plans à l'apply, protection fail-open et denylist, validation des noms sur install/pin/unpin, hold, verrous/flock, codes de sortie hors remove texte, démarrage privilégié et sourcing, identité catalogue et variantes, historique/doctor, token argv, installeur, workflows, catalogue, documentation de statut. Ce sont les lots B à E de l'audit, en réserve. Si un correctif A1-A3 semble exiger un de ces sujets, arrête-toi et rapporte au lieu d'élargir.

Documentation : mettre à jour uniquement ce que ce lot change — sémantique --dry-run sur apply/config dans docs/JSON-API.md, et toute affirmation README/SECURITY devenue fausse ou enfin vraie sur remove. Pas de passe documentaire générale.

Rapport final honnête : pour chaque PR, reproduction avant/après, compteurs de tests exacts (fichiers, échecs, sautés), CI, et limitations restantes. Ne déclare aucun P0 fermé sans le test d'acceptation correspondant vert.
