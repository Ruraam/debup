SubQ, ajustement du lot C Debup avant fusion, décision de Rom sur les points de contrat de ton rapport.

État vérifié par Muse sur GitHub le 2026-12-21 : main à 0ec5008b3f23, cinq PR en brouillon empilées, CI 9/9 verte sur chacune, têtes #24 df2295519bf5, #25 f78fb5470a9c, #26 45056daaa35c, #27 8ccf38ef711a, #28 ee4a9ee0201a. Aucune fusion pour l'instant.

Rom valide explicitement les points de contrat 1, 3 et 4 de ton rapport : name JSON = nom catalogue, apply réussi non journalisé en applied:true/complete:false, doctor en complete:false là où il affichait « ok ».

Rom refuse le point 2 tel quel. Décision : la priorité APT par défaut est conservée, pour préserver la compatibilité historique et la stabilité de Debian. install <nom> sans source explicite suit le comportement historique : APT d'abord quand le paquet y est disponible. La sélection explicite d'une source doit être possible, déterministe et sans substitution silencieuse.

Ajustement exigé, sur la branche C2 (#25), puis rebase de C3, C4, C5 dans l'ordre :
1. Sélection explicite de source, texte et JSON : catalog:<paquet catalogue> vise exactement l'entrée catalogue (déjà présent dans C2, à conserver et documenter) ; apt:<paquet> vise exactement APT. Toute autre forme préfixée inconnue est refusée nommément, jamais interprétée en silence. La validation des cibles B1-1 reste fermée : ces deux préfixes sont les seuls ajouts, aucun autre syntaxe APT déguisée ne passe.
2. Sans préfixe : priorité APT historique. Si le paquet n'est pas disponible en APT mais existe au catalogue, le repli catalogue reste possible uniquement s'il était le comportement historique, et la source réellement choisie est toujours affichée/rapportée avant confirmation, texte et JSON. Aucune substitution silencieuse dans aucun sens : source demandée indisponible = refus nommé, pas de bascule vers l'autre source.
3. Le plan JSON porte la source choisie de façon explicite et additive (champ documenté dans le contrat, compatibilité DebAI-Launcher préservée : DebAI doit pouvoir transmettre la source choisie par l'utilisateur et relire celle du plan ; aucun champ existant ne change de nom, de type ou de sémantique). L'apply exécute la source du plan, jamais une re-résolution.
4. Variantes inchangées : catalog:espanso-wayland sélectionne exactement cette variante avec discrimination d'asset ; un nom de repo ambigu reste refusé package_identity_ambiguous.
5. Tests ajustés avec la même force, aucun test affaibli : nom présent en APT et au catalogue sans préfixe -> APT ; apt:<nom> -> APT même si le catalogue le porte ; catalog:<nom> -> catalogue même si APT le porte ; source explicite indisponible -> refus nommé sans bascule ; plan JSON portant la source, apply fidèle à la source du plan. Liste dans ton rapport les tests modifiés et pourquoi.
6. Rebase C3, C4, C5 sur la nouvelle tête C2, sans changement de contenu au-delà de la résolution mécanique. Relance les suites concernées à chaque tête et attends la CI complète des cinq PR : toutes vertes. Si un échec révèle une cause distincte, arrête-toi et rapporte.

Hors périmètre : aucun autre sujet du lot C ne rouvre, lots D/E et P2 umask inchangés. Aucune fusion, aucune release, aucun tag. Rapport final : nouvelles têtes des cinq PR, compteurs, CI par PR, syntaxe de source exacte texte et JSON, comportement sans préfixe prouvé par test, limitations restantes.
