# Debup en ZYQ — captures Rom (2026-12-25)

Transcription des captures envoyées par Rom le 2026-12-25 à
04:01 CET, message « Debup en zyq ».

Environnement : root@localhost, script
/root/debup-zyq/debup.zyq exécuté par zyq --allow-all.

Première tentative zyq --allow-all ... search fastfetch :
E_IO cannot read ... No such file or directory, 1:1. Erreur de
commande, pas du programme.

Commande zyq --allow-all /root/debup-zyq/debup.zyq search
fastfetch : Searching APT and GitHub... (fastfetch)
APT (2) : fastfetch neofetch-like, hyfetch.
Catalog (1) : fastfetch (github) fastfetch-cli/fastfetch.
GitHub (10) : fastfetch-cli/fastfetch 25725 étoiles, LierB 459,
sqlsec 91, harilvfs 65, eldritch-theme 49, decksters-lab 79,
Maheswara660 30, deepin-community 2, Chintanpatel24 61,
dacrab 71.

Aide --help : debup 5.0.0-zyq - Hybrid package manager
(APT + GitHub Releases). Usage dbp <command> [options].
Commandes install remove search info inspect update upgrade
list pin unpin stats doctor history undo plan config catalog
token clean version help. Options --dry-run --yes --json
--jsonl. Exemples dbp search ripgrep, install BurntSushi/ripgrep.

Constat : Debup réécrit/exécuté en ZYQ fonctionne sur recherche
réelle APT + catalogue + GitHub et aide complète. Aucune
installation testée dans ces captures, aucune qualification
complète déclarée.
