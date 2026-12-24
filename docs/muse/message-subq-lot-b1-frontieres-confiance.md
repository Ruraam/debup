SubQ, lot B1 Debup « frontières de confiance CLI », première tranche du lot B de l'audit complet du 2026-12-20. Le lot A est clôturé et fusionné ; la seconde tranche B2 (upgrade complet/reprise, verrous, démarrage sans privilège, codes de sortie, simulations non élevées et postconditions) reste en réserve et n'est pas dans ce message.

Point de départ figé : main à 9972303eaa60e9bbbd33302e815f57d7446ecb8e (fusion #14 du lot A), aucune PR ouverte, 8 suites de tests vertes avec umask 022, CI verte, parité debup/dbp. Confirme ce départ dans ton premier rapport.

Périmètre strict : quatre PR en brouillon empilées, dans l'ordre B1-1 -> B1-2 -> B1-3 -> B1-4, une par sujet. Chaque PR : reproduction du défaut avant correctif (test qui échoue sur la base), correctif minimal, tests d'acceptation, parité debup/dbp à l'octet près, nouveaux messages via les clés de locales dans les 6 langues, documentation limitée à ce que la PR change. Tu prépares les PR et tu t'arrêtes : aucune fusion sans validation explicite de Rom.

B1-1 — Valider les cibles partout, fermer la syntaxe APT
Constat : la regex de nom ^[a-z0-9][a-z0-9+.-]*$ n'existe que pour l'affichage et le remove texte du lot A. install APT (texte et plan JSON), pin et unpin passent la cible telle quelle à apt-get/apt-mark : `install 'foo=1.0-vulnérable'` (downgrade), `install 'foo/stable'`, `install '/tmp/evil.deb'` (contourne validation et checksum), `install 'lib.*'`, suffixes +/-, pin commençant par '-'. info/inspect injectent le repo non validé dans l'endpoint API.
Exigé :
- Un validateur unique de nom de paquet (regex ci-dessus, pas de suffixe d'architecture dans ce lot) appliqué avant tout appel APT/apt-mark/réseau sur : install APT texte, plan install APT JSON, pin, unpin. Cible invalide = refus explicite, exit non nul (enveloppe JSON usage/invalid_target côté JSON), aucun appel externe.
- Aucun nouveau flag : pas de downgrade par syntaxe, pas d'installation de .deb local dans ce lot. Ce sont des fonctions à décider séparément, pas des syntaxes à laisser passer.
- info/inspect (texte et JSON) : même validation owner/repo que le plan install GitHub, avant tout appel API ; URL github.com normalisée comme aujourd'hui seulement si le résultat passe la regex.
- Les chemins GitHub owner/repo[@tag] valides et les noms APT ordinaires ne changent pas de comportement.
Acceptation : matrice de cibles rejetées (=, /, regex, chemin local, suffixe +/-, début par '-', repo avec ../ ou caractères de contrôle) sans aucun appel mocké ; cibles valides toujours acceptées.

B1-2 — Protection des paquets essentiels fail-closed
Constat : debup_json_load_protected lit ${ROOTFS:-}/var/lib/dpkg/status et retourne un ensemble vide sans erreur si le fichier est absent/illisible ; le parseur ne réinitialise pas le paquet courant entre stanzas ; seuls Essential/Protected comptent.
Exigé :
- Statut dpkg absent, illisible ou vide = échec explicite du chargement, jamais ensemble vide silencieux. Tout plan ou remove qui dépend de la protection refuse alors de continuer avec une erreur nommée ; les affichages search/list ne doivent pas afficher protected:false sur la base d'un chargement échoué (champ null ou erreur, au choix documenté dans le schéma JSON).
- ROOTFS n'est honoré qu'en mode test explicite DEBUP_TEST_MODE=1 ; sinon le chemin système réel est utilisé.
- Parseur corrigé : réinitialisation entre stanzas, test sur statut multi-stanzas.
- Denylist explicite en plus des champs dpkg : apt, dpkg, debup, systemd, sysvinit-core. Elle s'applique à la cible et aux victimes transitives, texte et JSON.
Acceptation : statut absent/illisible/ROOTFS trompeur sans mode test = aucun plan remove émis, erreur explicite ; victime denylistée refusée en la nommant ; statut normal inchangé.

B1-3 — Plans transactionnels : schéma strict, provenance, permissions
Constat : debup_tx_load_plan ne vérifie que « objet JSON avec transaction_id chaîne ». L'apply passe .package tel quel à apt-get, sans re-contrôle protégé/hold ; PLAN_DIR est surchargeable par l'environnement, créé sans chmod, plans écrits sans mode explicite, .deb stagé 0644, ID = date+PID+3 octets d'aléa. Le fingerprint prouve la cohérence, pas l'origine.
Exigé :
- Validation de schéma complète au chargement, avant tout appel APT : action exactement celle attendue par la commande apply, transaction_id égal au nom de fichier et au format, package conforme à la regex B1-1, repo null ou owner/repo valide, source_from/source_to dans l'énumération existante, versions valides au sens dpkg ou null selon l'action, simulate_sha256/fingerprint/deb_sha256 en hexadécimal 64 ou null selon l'action, removals tableau de noms valides. Tout écart = refus nommé (plan_invalid), aucun appel APT, plan conservé pour diagnostic sauf expiration normale.
- Re-contrôles à l'apply, en plus du fingerprint : cible/victimes protégées ou denylistées (B1-2) refusées pour remove ; paquet hold refusé pour install/remove/upgrade (voir B1-4 pour la règle hold).
- PLAN_DIR : /var/lib/debup/plans par défaut, créé 0700 root ; DEBUP_PLAN_DIR honoré uniquement avec DEBUP_TEST_MODE=1. Plans écrits en 0600, création exclusive, .deb stagé 0600. Un répertoire de plans existant avec des permissions plus larges est resserré ou refusé, au choix documenté, mais jamais utilisé tel quel en silence.
- Nouveaux ID : au moins 128 bits d'aléa. Les plans en attente au format actuel deviennent invalides au déploiement : c'est accepté (expiration 24 h), à documenter dans docs/JSON-API.md avec l'erreur rendue.
Acceptation : plan forgé, modifié champ par champ, croisé entre actions, ID différent du fichier, permissions larges, surcharge d'environnement sans mode test : refus avant tout appel APT mocké ; plan légitime des trois actions toujours applicable ; stat des fichiers/répertoire conforme.

B1-4 — Hold respecté partout, suivi de repo fidèle
Constat : le contrôle apt-mark showhold n'existe que dans le chemin texte GitHub. Install APT, plan JSON et apply peuvent mettre à jour un paquet épinglé. Et réinstaller un paquet suivi depuis un autre repo ne met pas à jour sources.list : les mises à jour continuent d'être cherchées chez l'ancien repo, en silence.
Exigé :
- Règle unique : un paquet hold n'est ni installé, ni mis à jour, ni supprimé par Debup, sur aucun chemin (texte, plan JSON, apply, upgrade). Refus nommé indiquant de désépingler d'abord (unpin). Aucun flag de contournement dans ce lot. Le contrôle est refait à l'apply (un hold posé entre plan et apply bloque l'apply, plan conservé).
- Réinstallation depuis un repo différent : l'entrée de suivi est mise à jour vers le nouveau repo, le changement est affiché (texte) ou présent dans l'enveloppe (JSON), et journalisé dans l'historique. Même repo = aucun changement, comme aujourd'hui.
- Upgrade : les paquets hold sont listés comme ignorés pour cause de hold, pas comptés comme à jour ni comme échecs.
Acceptation : paquet hold refusé sur les quatre chemins sans appel APT de mutation ; hold posé après le plan bloque l'apply ; réinstall depuis un fork met à jour le suivi et le signale ; upgrade rapporte les hold ignorés.

Hors périmètre, à ne pas toucher : tranche B2 (complete/reprise/cancel d'upgrade, flock, démarrage/élévation/sourcing/PATH/LANG, codes de sortie hors cas ci-dessus, simulations non élevées, postconditions), lots C à E (identité catalogue, historique/doctor, token argv, installeur, workflows, chaîne d'approvisionnement, documentation de statut), P2 umask des tests. Si un correctif semble exiger un de ces sujets, arrête-toi et rapporte au lieu d'élargir.

Rapport final honnête : pour chaque PR, reproduction avant/après, compteurs de tests exacts (fichiers, échecs, sautés), CI, limitations restantes. Aucun sujet déclaré fermé sans son test d'acceptation vert. Aucune fusion, aucune release, aucun tag.
