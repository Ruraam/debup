SubQ, lot C Debup « identité et traçabilité », suite de l'audit complet du 2026-12-20. Les lots A, B1 et B2 sont clôturés et fusionnés.

Point de départ figé : main à 0ec5008b3f23e2ec77a4158ebf5a11a9adbd9ce7 (fusion #23, fin de la tranche B2), aucune PR ouverte, 8 suites de tests vertes avec umask 022, CI verte, parité debup/dbp. Confirme ce départ dans ton premier rapport. Si main a bougé par un commit automatique de synchronisation catalogue, signale-le et pars du nouveau main en le nommant ; ne revert jamais un tel commit.

Périmètre strict : cinq PR en brouillon empilées, dans l'ordre C1 -> C2 -> C3 -> C4 -> C5, une par sujet. Chaque PR : reproduction du défaut avant correctif (test qui échoue sur la base), correctif minimal, tests d'acceptation, parité debup/dbp à l'octet près, nouveaux messages via les clés de locales dans les 6 langues, documentation limitée à ce que la PR change. Tu prépares les PR et tu t'arrêtes : aucune fusion sans validation explicite de Rom.

C1 — Identité catalogue liée
Constat : le champ expected_package du catalogue n'est peuplé nulle part ; le .deb téléchargé peut déclarer un Package: différent de celui affiché et confirmé par l'utilisateur, sans détection. L'identité confirmée n'est pas l'identité installée.
Exigé :
- expected_package est toujours déterminé : par défaut le nom de paquet du catalogue, explicitement dans curated_extras.txt quand le Package: réel diffère du nom catalogue (cas uraam/ulpm à vérifier et peupler). Le script de synchronisation génère le champ pour chaque entrée ; les fichiers catalogue du dépôt sont régénérés dans cette PR, mécaniquement, sans changement de sélection.
- À la validation du .deb stagé, texte et JSON, build et apply : Package: lu dans le .deb comparé à expected_package ; écart = refus nommé (package_identity_mismatch) avant toute simulation d'installation, rien n'est installé, le plan n'est pas créé ou est invalidé.
- Une entrée catalogue malformée (champs manquants, expected_package invalide comme nom de paquet Debian) est rejetée à la lecture avec cause nommée, pas traitée en silence.
Acceptation : .deb mocké déclarant un autre Package: refusé aux deux interfaces ; entrée sans champ explicite validée contre son nom catalogue ; extras peuplés ; régénération catalogue sans diff de sélection.

C2 — Variantes même-repo exposées
Constat : plusieurs entrées catalogue partagent le même repo GitHub (variantes type espanso/espanso-wayland) ; la déduplication par repo ne garde que la première, la variante masque la base et l'utilisateur ne peut pas choisir.
Exigé :
- La déduplication se fait par couple (repo, paquet), jamais par repo seul. search texte et JSON exposent toutes les variantes d'un même repo, chacune avec son nom de paquet distinct.
- L'installation par nom de paquet catalogue sélectionne exactement cette variante ; aucune substitution silencieuse.
- Le tri et l'affichage restent stables et déterministes à catalogue égal.
Acceptation : fixture catalogue avec deux variantes même repo ; search les montre toutes les deux aux deux interfaces ; install de chacune vise son propre expected_package.

C3 — Historique protégé et fiable
Constat : l'historique est appendé en root via tee -a sans refus de symlink ni permissions imposées (typiquement 644, inventaire des paquets GitHub lisible par tout utilisateur local) ; id par wc -l sans verrou, appends qui se collent sans newline final, lignes corrompues silencieusement jetées, échecs d'écriture avalés alors que la documentation promet que chaque transaction est journalisée.
Exigé :
- Fichier d'historique en 0600, répertoire protégé comme le répertoire de plans B1-3, refus si symlink ou propriétaire/mode non conformes, création sûre au premier usage. Un historique existant en 644 est resserré en 0600 ou refusé avec cause nommée, au choix documenté.
- Append atomique sous le verrou de mutation B2-2 : id monotone unique même en concurrence, newline final garanti avant append, une ligne JSON complète par transaction, jamais de lignes collées.
- Échec d'écriture de l'historique : rapporté dans la sortie de la commande (champ d'erreur JSON / message texte), jamais avalé ; la transaction elle-même n'est pas annulée rétroactivement, mais son succès n'est pas présenté comme journalisé.
- Lignes corrompues à la lecture : comptées et rapportées (voir C4), jamais jetées en silence.
Acceptation : permissions et symlink testés ; appends concurrents sans doublon d'id ni ligne collée ; échec d'écriture simulé visible dans la sortie ; historique 644 préexistant traité selon le choix documenté.

C4 — Doctor/history honnêtes, contrat JSON
Constat : dpkg --audit en échec donne « ok », historique corrompu donne complete:true et « no failures », le catalogue n'est que compté en lignes ; un front-end conclut à un système sain sur données illisibles. Par ailleurs json_number_or_null émet du JSON invalide sur zéros de tête (007) et history show 007 ne produit aucun objet JSON sur stdout.
Exigé :
- Toute donnée partielle ou illisible rend complete:false avec la cause nommée, texte et JSON : audit dpkg en échec ou illisible, lignes d'historique corrompues (avec leur nombre), catalogue malformé (validation de format réelle, pas un comptage de lignes), sources illisibles.
- doctor ne dit « ok » que sur des contrôles réellement exécutés et réussis ; un contrôle non exécuté est rapporté comme tel. Le prune des plans expirés reste régi par B2-3.
- Nombres JSON toujours valides : zéros de tête normalisés, history show accepte 007 et rend l'objet JSON attendu ; toute sortie JSON reste parseable par jq dans les tests.
Acceptation : matrice doctor/history sur données saines, partielles et corrompues avec complete et causes assertés ; 007 normalisé aux deux endroits ; aucune sortie JSON invalide.

C5 — Token hors argv, plancher de version fail-closed
Constat : le token GitHub passe dans l'argv de curl, lisible via /proc/<pid>/cmdline par les autres utilisateurs locaux pendant la requête ; le fichier token n'est vérifié ni en permissions ni en symlink à la lecture. Par ailleurs un tag non convertible en version dpkg désactive le plancher de version : tout paquet est accepté, downgrade silencieux possible, alors que SECURITY.md affirme l'inverse.
Exigé :
- Le token ne transite plus jamais par l'argv d'un processus : en-tête d'autorisation passé à curl via --config sur stdin ou mécanisme équivalent sans fichier temporaire lisible. Aucun chemin, y compris rate_limit et cache API, ne doit exposer le token en argv ; test par journal des arguments mockés.
- Lecture du token : refus si symlink, si permissions plus larges que 0600, ou si propriétaire différent de l'utilisateur effectif ; cause nommée, repli anonyme seulement si l'utilisateur le demande explicitement, jamais en silence.
- Plancher de version fail-closed : tag ou version cible non convertible en version dpkg valide = refus nommé avant téléchargement ou avant apply selon le point de détection, texte et JSON. Aucun downgrade silencieux ; SECURITY.md aligné sur le comportement réel si un écart subsiste.
Acceptation : argv mocké sans token sur tous les appels curl authentifiés ; token en 644 ou symlink refusé ; tag inconvertible refusé aux deux interfaces ; downgrade détecté refusé.

Hors périmètre, à ne pas toucher : lot D (catalogue en PR avec revue, signature des artefacts, actions épinglées, pinning APT, installeur), lot E (documentation de statut, tests conteneur), P2 umask des tests, flags globaux avalés et arguments surnuméraires, rotation de l'historique, injection terminal ANSI. Si un correctif semble exiger un de ces sujets, arrête-toi et rapporte au lieu d'élargir.

Rapport final honnête : pour chaque PR, reproduction avant/après, compteurs de tests exacts (fichiers, échecs, sautés), CI, limitations restantes. Aucun sujet déclaré fermé sans son test d'acceptation vert. Aucune fusion, aucune release, aucun tag.


Addendum au lot C, qui précise C1 et C2 sur les variantes même-repo (4 repos, 9 entrées : espanso/espanso-wayland, veracrypt/veracrypt-console, icy-draw/icy-term/icy-view, episteme/episteme-oss) :

C1, identité des variantes : l'expected_package d'une variante n'est pas forcément son nom catalogue, et deux variantes du même repo peuvent partager le même Package: réel. Vérifie individuellement ces 9 entrées et les extras uraam/ulpm contre le Package: réel de leur .deb (ou la recette deb-get quand elle le détermine), et peuple les mappings explicites partout où il diffère du nom catalogue. Pour les entrées deb-get, le mapping explicite vit dans le 4e champ de curated_db.txt, que scripts/sync_catalog.sh préserve déjà d'une régénération à l'autre : prouve cette préservation par un test de synchro. Le défaut « expected = nom catalogue » reste l'hypothèse pour les autres entrées, documentée comme telle ; un mismatch sur une entrée sans mapping explicite reste un refus nommé, et le message d'erreur indique le mapping à ajouter. Ton rapport liste les mappings explicites ajoutés avec leur source de vérification, et dit honnêtement que les 591 identités n'ont pas toutes été vérifiées contre l'amont.

C2, discrimination d'asset : exposer les variantes ne suffit pas. Quand une release contient les assets de plusieurs variantes, l'installation d'une variante doit choisir l'asset de cette variante (token de variante dans le nom d'asset ou mapping explicite), jamais le premier asset compatible. Si les assets sont indiscernables pour la variante demandée, refus nommé plutôt que substitution silencieuse. Acceptation renforcée : fixture de release contenant les assets des deux variantes (type x11/wayland ou gui/console), install de chaque variante télécharge son propre asset aux deux interfaces ; fixture indiscernable refusée nommément.


Addendum 2 au lot C Debup, garde-fous complémentaires, strictement dans le périmètre du lot. Ils précisent les acceptations existantes, ils n'ajoutent aucun sujet.

C1/C2 — Chaîne d'identité complète : la correspondance catalogue -> variante -> asset -> architecture -> identité Debian réelle (Package:) est vérifiée de bout en bout avant installation. Toute ambiguïté à un maillon (plusieurs assets candidats pour la variante et l'architecture demandées, identité réelle différente de l'expected_package) est un refus nommé, jamais une sélection arbitraire du premier candidat. Acceptation : fixture avec deux assets compatibles indiscernables pour la même variante et architecture refusée nommément aux deux interfaces.

C3 — Identifiants monotones et verrou non imbriqué : les id d'historique restent strictement monotones malgré lignes corrompues ou lignes supprimées en fin de fichier ; un id déjà émis n'est jamais réémis (compteur persistant ou mécanisme équivalent, documenté). L'écriture de l'historique, appelée depuis des commandes qui tiennent déjà le verrou de mutation B2-2, ne doit jamais tenter de le réacquérir : aucun interblocage possible, prouvé par un test d'écriture d'historique sous verrou déjà tenu.

C5 — Aucune fuite du token : le token n'apparaît ni dans l'argv, ni dans les traces Bash (set -x et équivalents), ni dans les messages d'erreur, ni dans les logs et l'historique. Les redirections HTTP ne transmettent pas l'en-tête d'autorisation à un domaine autre que l'API GitHub ; le comportement de curl sur redirection inter-domaine est vérifié par test mocké, pas supposé. Acceptation : journal complet d'une commande authentifiée (arguments, stderr, logs) sans occurrence du token.

Contrat JSON : compatibilité préservée avec DebAI-Launcher, consommateur réel de l'API JSON schéma 1. Tout nouveau champ est additif, tout nouveau code d'erreur est documenté dans le contrat, aucun champ existant ne change de nom, de type ou de sémantique sans le signaler explicitement dans ton rapport comme rupture à valider par Rom avant fusion.

Tests : aucun test existant n'est affaibli, supprimé ou rendu plus permissif pour obtenir une CI verte. Si un test existant contredit le nouveau comportement exigé par le lot, le test est mis à jour pour asserter le nouveau comportement avec la même force, et le changement est listé dans ton rapport.
