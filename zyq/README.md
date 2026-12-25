# debup-zyq

Réécriture en [Zyq](https://github.com/Ruraam/Zyq) de [debup](https://github.com/Uraam/debup) (gestionnaire hybride APT + GitHub Releases).

## Origine

- Programme original : https://github.com/Uraam/debup (Bash, GPL-3.0)
- Langage cible : https://github.com/Ruraam/Zyq

## Exécution

Avec le binaire `zyq` :

```sh
zyq debup.zyq --help
zyq debup.zyq search ripgrep
zyq debup.zyq info BurntSushi/ripgrep
zyq debup.zyq install BurntSushi/ripgrep
zyq debup.zyq install ripgrep          # paquet APT
zyq debup.zyq list
zyq debup.zyq update
zyq debup.zyq upgrade
zyq debup.zyq doctor
zyq debup.zyq --json stats
```

Ou directement (shebang) :

```sh
chmod +x debup.zyq
./debup.zyq --help
```

## Portée

Portage Zyq du cœur de debup (CLI, recherche APT+GitHub, info/inspect, install APT/GitHub, suivi des sources, update/upgrade, pin/unpin, stats/doctor/history/token/clean, mode JSON schéma 1 pour les commandes de lecture). 

Les opérations système (apt, dpkg, curl, sha256sum) sont orchestrées via `run()` comme dans l'original. Certaines fonctions avancées de l'original (transactions planifiées complètes, catalogue complet, prompts interactifs TTY, sandboxing/signatures avancées) sont simplifiées dans ce port.
