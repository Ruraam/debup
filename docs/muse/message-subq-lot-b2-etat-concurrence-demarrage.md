SubQ, tranche B2 Debup « état, concurrence, démarrage », seconde tranche du lot B de l'audit complet du 2026-12-20. Les lots A et B1 sont clôturés et fusionnés.

Point de départ figé : main à ec45d1d0093e9b1a750a561916a662de9c332548 (fusion #18 du lot B1), aucune PR ouverte, 8 suites de tests vertes avec umask 022, CI verte, parité debup/dbp. Confirme ce départ dans ton premier rapport.

Périmètre strict : cinq PR en brouillon empilées, dans l'ordre B2-1 -> B2-2 -> B2-3 -> B2-4 -> B2-5, une par sujet. Chaque PR : reproduction du défaut avant correctif (test qui échoue sur la base), correctif minimal, tests d'acceptation, parité debup/dbp à l'octet près, nouveaux messages via les clés de locales dans les 6 langues, documentation limitée à ce que la PR change. Tu prépares les PR et tu t'arrêtes : aucune fusion sans validation explicite de Rom.

B2-1 — Upgrade : complete honnête, reprise, annulation récursive
Constat : dans debup_tx_build_upgrade_plan, un échec de fetch GitHub, un tag non normalisable, une entrée sources malformée ou un paquet suivi non installé font continue en silence sans alimenter sub_errors ; complete peut donc valoir true alors que des mises à jour GitHub n'ont pas été vérifiées. L'apply fait le dist-upgrade APT puis les sous-plans en séquence et s'arrête au premier échec : le plan principal reste mais un nouvel apply échoue en plan_stale, sans reprise. plan --cancel ne supprime pas les sous-plans, qui restent applicables individuellement.
Exigé :
- Tout échec de vérification rend le plan incomplet : fetch en échec (quota, réseau, 404), tag présent mais version non normalisable, entrée sources malformée, paquet suivi non installé. Chaque cas alimente subplan_errors en nommant le paquet et la cause ; complete:false ; un plan incomplet reste inapplicable comme aujourd'hui. Seuls les cas légitimes restent silencieux : version GitHub inférieure ou égale à l'installée, paquet hold (déjà rapporté held_skipped).
- Reprise d'apply : l'avancement est persisté dans le plan principal (réécriture atomique, mêmes permissions B1-3) après le dist-upgrade APT et après chaque sous-plan appliqué. Un nouvel apply du même plan reprend où il s'était arrêté : pas de second dist-upgrade si l'étape est marquée faite, seuls les sous-plans restants sont appliqués, les contrôles B1 (schéma, hold, fingerprint des sous-plans) restent refaits. L'erreur d'un apply interrompu nomme l'étape et le paquet en échec, et dit que le plan est reprenable.
- plan --cancel sur un plan upgrade supprime aussi tous ses sous-plans et leurs .deb stagés. Cancel d'un plan déjà partiellement appliqué : refus nommé, rien n'est supprimé, l'état d'avancement est rapporté.
Acceptation : fetch en échec, tag invalide, source malformée, suivi non installé => complete:false avec cause nommée, apply refusé ; échec du 2e sous-plan puis reprise => dist-upgrade exécuté une seule fois au total, sous-plans restants appliqués, plan supprimé à la fin ; cancel d'upgrade ne laisse aucun sous-plan applicable ; cancel après début d'apply refusé.

B2-2 — Verrou de mutation
Constat : aucun flock dans le monolithe. sources.list est un read-modify-write non verrouillé (installs parallèles GUI+CLI = entrée de suivi perdue), deux apply du même plan peuvent passer chargement et simulation en parallèle, le prune des plans peut supprimer pendant un apply.
Exigé :
- Un verrou exclusif unique couvre toute mutation d'état Debup : écriture de sources.list, création/apply/cancel/prune de plans, config set, pin/unpin, install/remove/upgrade texte et JSON. Les lectures pures (search, list, info, inspect, stats, catalog, history, config sans set) ne prennent pas le verrou.
- Fichier de verrou sous /var/lib/debup, créé avec les mêmes règles de permissions que le répertoire de plans B1-3 ; chemin surchargeable uniquement avec DEBUP_TEST_MODE=1. Attente bornée à 30 secondes, puis refus nommé (lock_timeout, enveloppe JSON côté JSON), jamais d'attente infinie. Le verrou est libéré sur tous les chemins de sortie, y compris signaux.
- Pas de verrou imbriqué mortel : les appels internes (sous-plans d'upgrade, helpers partagés) ne reprennent pas le verrou.
Acceptation : N installs parallèles mockés => N entrées de suivi ; double apply simultané du même plan => un succès, un refus propre ; prune pendant apply ne supprime pas le plan en cours ; verrou tenu plus de 30 s => refus nommé ; lecture pendant mutation non bloquée.

B2-3 — Démarrage sans privilège, sourcing vérifié
Constat : avant le parsing, Debup source les helpers, /etc/debup/config.sh sans contrôle propriétaire/permissions (il peut redéfinir chemins et fonctions), et une locale dérivée de LANG/LC_ALL non assaini (LANG=../../tmp/x source hors du répertoire des locales). Ensuite sudo/doas est exigé et /etc/debup créé pour toute commande, même help/search/stats. Les commandes externes sont résolues via le PATH de l'appelant, y compris en root.
Exigé :
- Parsing des flags et de la commande avant toute élévation et toute écriture. help, search, list, info, inspect, stats, catalog, history et config sans set fonctionnent sans sudo/doas et sans écrire dans /etc ni /var/lib. doctor ne prune les plans expirés que s'il peut le faire sans élévation nouvelle, sinon il le rapporte comme non fait. L'élévation est demandée paresseusement, uniquement par les commandes qui mutent, au moment de muter.
- config.sh n'est sourcé que s'il appartient à root et n'est inscriptible ni par le groupe ni par les autres ; sinon refus explicite nommant le fichier et les permissions, avant toute commande. Même règle pour les helpers et locales sourcés quand ils sont hors de l'arbre d'installation.
- USER_LANG contraint à la liste blanche des locales livrées (en, fr, de, es, it, pt) ; toute autre valeur retombe sur en.
- PATH sain forcé en tête du script (/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin), sans retirer les chemins nécessaires aux tests en mode DEBUP_TEST_MODE=1.
- Le comportement en root (invité DebAI) et sous sudo/doas pour les mutations ne change pas.
Acceptation : help/search/stats sans mock sudo dans le journal et sans écriture /etc ; LANG hostile ignoré ; config.sh inscriptible par non-root refusé avant exécution ; PATH piégé sans effet hors mode test ; mutation normale toujours élevée.

B2-4 — Codes de sortie et résumés honnêtes en texte
Constat : échec pin/unpin = exit 0 ; annulation ou refus pendant upgrade texte ni comptés ni propagés, résumé « tout à jour », exit 0 ; search ne compte que le statut 1 comme échec, annulation et pinned donnent exit 0.
Exigé :
- pin/unpin en échec apt-mark : exit non nul, message d'échec, pas de message de succès.
- upgrade texte : chaque paquet est compté dans une seule catégorie (mis à jour, déjà à jour, annulé/refusé par l'utilisateur, hold ignoré, échec). Le résumé affiche les comptes réels. Exit 0 seulement si aucun échec ni annulation ; exit 3 si annulation sans échec ; exit 1 si au moins un échec.
- search texte : annulation = exit 3, échec de recherche = exit 1, succès = 0 ; un résultat pinned n'est ni un succès silencieux ni un échec, il est rapporté comme tel.
- Aucun autre changement de comportement texte dans cette PR ; le JSON ne change pas.
Acceptation : matrice de cas mockés pin/unpin/upgrade/search avec exit codes et résumés assertés, y compris upgrade mixte succès+annulation+échec.

B2-5 — Simulations non élevées, postconditions à l'apply
Constat : toutes les simulations apt-get --simulate tournent via sudo alors qu'elles n'en ont pas besoin : la phase plan exige le privilège qu'elle doit différer et met le credential sudo en cache avant l'apply. À l'apply, aucune postcondition : la version finale n'est pas comparée à version_to, l'historique retombe sur la valeur du plan si la lecture échoue, remove ne vérifie pas la disparition.
Exigé :
- Aucune simulation via ELEVATE, texte et JSON, build et re-simulation d'apply. Si une simulation échoue, erreur nommée comme aujourd'hui, jamais de repli silencieux vers sudo.
- Postconditions avant tout applied:true et tout historique de succès : install => version installée lue après coup égale version_to du plan ; remove => paquet absent ; upgrade => chaque sous-plan passe sa postcondition install. Écart = applied:false, complete:false, erreur nommée (postcondition_failed) décrivant attendu et constaté, historique en échec, plan conservé ou supprimé selon qu'une reprise B2-1 est possible, au choix documenté.
- L'historique n'enregistre jamais une version lue du plan à la place d'une version constatée.
Acceptation : journal mocké sans sudo sur les simulations ; apply dont le mock laisse une mauvaise version ou un paquet encore présent => postcondition_failed, pas d'historique de succès ; apply normal inchangé.

Hors périmètre, à ne pas toucher : lots C à E (identité catalogue et variantes, historique/doctor au-delà du prune B2-3, token argv, installeur, workflows, chaîne d'approvisionnement, documentation de statut), P2 umask des tests, flags globaux avalés et arguments surnuméraires, signaux au-delà de la libération du verrou B2-2, clean sur chemin d'environnement. Si un correctif semble exiger un de ces sujets, arrête-toi et rapporte au lieu d'élargir.

Rapport final honnête : pour chaque PR, reproduction avant/après, compteurs de tests exacts (fichiers, échecs, sautés), CI, limitations restantes. Aucun sujet déclaré fermé sans son test d'acceptation vert. Aucune fusion, aucune release, aucun tag.
