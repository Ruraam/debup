<div align="center">

<img src="assets/debup-animated.svg" alt="Logo animado de debup" width="560">

# debup

> **Document status: current** (debup 5.0.0, commit `49e465e`) — see [Document status](docs/DOCUMENT-STATUS.md).

### El puente entre GitHub Releases y APT.

**Descubrir · Inspeccionar · Instalar · Seguir · Actualizar**

Un gestor de paquetes libre y ligero para Debian y Ubuntu que conecta APT con paquetes `.deb` compatibles publicados en GitHub Releases.

<p>
<a href="https://github.com/Ruraam/debup/releases"><img src="https://img.shields.io/github/v/release/Ruraam/debup?style=for-the-badge&color=16a34a" alt="Última versión"></a>
<a href="https://github.com/Ruraam/debup/actions"><img src="https://img.shields.io/github/actions/workflow/status/Ruraam/debup/installer-validation.yml?branch=main&style=for-the-badge&label=CI" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/licencia-GPL--3.0-2563eb?style=for-the-badge" alt="GPL-3.0"></a>
<a href="https://www.gnu.org/software/bash/"><img src="https://img.shields.io/badge/shell-Bash-4EAA25?style=for-the-badge&logo=gnubash&logoColor=white" alt="Bash"></a>
</p>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md)

**[📘 Guía en español](docs/GUIA_ES.md)** · [User guide](docs/USER_GUIDE.md) · [Guía francesa](docs/GUIDE_FR.md) · [Versiones](https://github.com/Ruraam/debup/releases)

**[Descargar la última versión](https://github.com/Ruraam/debup/releases/latest) · [Instalación](#instalación) · [Inicio rápido](#inicio-rápido) · [Problemas](https://github.com/Ruraam/debup/issues)**

</div>

---

## ¿Por qué debup?

Debian ofrece un ecosistema de paquetes fiable. GitHub Releases aloja miles de proyectos upstream. debup conecta ambos mundos en un flujo de trabajo basado en APT: permite descubrir paquetes compatibles, inspeccionarlos, instalarlos de forma nativa y seguir sus actualizaciones.

> **No es un sandbox:** los paquetes GitHub `.deb` se instalan como paquetes nativos del sistema. Sus scripts de mantenimiento pueden ejecutarse con privilegios de root.

## APT y GitHub en un mismo flujo de trabajo

| Objetivo | Comando |
|---|---|
| Descubrir paquetes | `dbp search terminal` |
| Inspeccionar un paquete upstream | `dbp inspect Ruraam/Uraam` |
| Instalar y seguir una release de GitHub | `dbp install Ruraam/Uraam` |
| Simular actualizaciones | `dbp upgrade --dry-run` |

## ✨ Funciones principales

| Función | Descripción |
|---|---|
| **Búsqueda unificada** | Busca paquetes APT y assets compatibles de GitHub Releases. |
| **Instalación directa** | Instala desde APT o desde un repositorio `owner/repo`. |
| **Versión específica** | Permite elegir una release con `owner/repo@tag`. |
| **Inspección** | Examina metadatos, archivos y scripts de mantenimiento antes de instalar. |
| **Integridad** | Verifica checksums SHA-256 publicados para las descargas compatibles. |
| **Protección APT** | Simula transacciones y rechaza planes que eliminarían paquetes instalados. |
| **Seguimiento** | Comprueba nuevas versiones de proyectos GitHub registrados. |
| **Dry-run** | Previsualiza las operaciones compatibles. |
| **API JSON** | Salida `--json` esquema 1 y búsqueda `--jsonl` en streaming para automatización e interfaces gráficas. |
| **Catálogo curado** | entradas sincronizadas con descripciones, categorías y arquitecturas declaradas. |
| **Diagnóstico e historial** | Comprobaciones `dbp doctor` y registro de cada transacción. |
| **Bloqueo de paquetes** | Usa `apt-mark hold/unhold`. |
| **Idiomas** | Mensajes CLI en inglés, francés, alemán, español, italiano y portugués. |

## Instalación

### Instalador interactivo

El instalador debe venir de una etiqueta de release inmutable, nunca de la rama `main` en movimiento. Descárguelo, verifique su SHA-256 publicado **antes** de ejecutarlo e inspecciónelo:

```bash
TAG=<tag-de-release>              # por ejemplo v5.0.0
EXPECTED_SHA256=<sha256-publicado> # notas de release / installer.sh.sha256
curl -fsSLO "https://raw.githubusercontent.com/Ruraam/debup/${TAG}/installer.sh"
printf '%s  installer.sh\n' "$EXPECTED_SHA256" | sha256sum -c -
less installer.sh
bash installer.sh
```

### Instalación no interactiva

```bash
bash installer.sh --yes
```

El instalador apunta a la misma release fijada, rechaza una etiqueta distinta y verifica el SHA-256 del `.deb` antes de instalarlo. También fija la huella de la clave del repositorio APT `0F43E2925658EB3CAC8BA4B6B3C2F87E36A62AE2` antes de confiar en ella. Un SHA-256 demuestra **integridad** (el archivo recibido es el publicado), no **autenticidad**: esta proviene de la huella GPG fijada o del repositorio APT firmado.

Revisa las opciones y advertencias del instalador antes de continuar. Para automatización de producción, inspecciona el script y fija una revisión que hayas verificado.

### Instalación alternativa mediante deb-get

Si ya utilizas [deb-get](https://github.com/wimpysworld/deb-get), debup está disponible en su catálogo oficial ([PR de integración #2209](https://github.com/wimpysworld/deb-get/pull/2209)).

```bash
deb-get install debup
```

### Actualizar

Desde el repositorio APT:

```bash
sudo apt update
sudo apt upgrade debup
```

Desde una instalación de release o fuentes:

```bash
dbp upgrade
```

## 🖥️ Vista previa del instalador

El instalador interactivo ofrece tres métodos: el repositorio APT oficial, la última versión de GitHub o una compilación local desde el código fuente.

<div align="center">
  <img src="assets/installer_menu1.jpg" alt="Instalador interactivo de debup con los tres métodos de instalación" width="560">
  <p><em>Elige el método que mejor se adapte a tu sistema.</em></p>
</div>

## Novedades de la 5.0

- **API JSON (esquema 1):** `dbp --json` para búsqueda (incluido streaming NDJSON), catálogo, inspección, estadísticas, configuración, diagnóstico, historial y transacciones — JSON puro en stdout, tokens nunca mostrados. Ver [docs/JSON-API.md](docs/JSON-API.md).
- **Planes transaccionales:** instalaciones, eliminaciones y actualizaciones simulan primero, previsualizan su plan y se aplican solo tras confirmación explícita y reverificación; los planes pueden cancelarse y caducan a las 24 horas.
- **Catálogo curado:** entradas sincronizadas desde deb-get con descripciones, categorías y arquitecturas declaradas.
- **Historial, diagnóstico, deshacer:** cada transacción se registra, `dbp doctor` diagnostica el sistema y `dbp undo` reinstala una versión anterior de GitHub verificada tras una simulación.

## Inicio rápido

```bash
# Buscar en APT y GitHub Releases
dbp search terminal

# Consultar e inspeccionar un proyecto
dbp info Ruraam/Uraam
dbp inspect Ruraam/Uraam

# Instalar y registrar un paquete GitHub
dbp install Ruraam/Uraam

# Instalar un paquete APT nativo
dbp install ripgrep

# Comprobar actualizaciones
dbp

# Aplicar actualizaciones
dbp upgrade

# Simular una operación
dbp upgrade --dry-run

# Mostrar fuentes registradas
dbp list

# JSON legible por máquina (esquema 1)
dbp --json search terminal
dbp --json install Ruraam/Uraam        # solo plan: previsualiza, nunca aplica
dbp --json install --apply <transaction_id>
dbp --json plan --cancel <transaction_id>
dbp doctor
dbp history
```

Para instalar una release concreta:

```bash
dbp install propietario/repositorio@vX.Y.Z
```

## Referencia de comandos

| Comando | Alias | Descripción |
|---|---|---|
| `install <owner/repo>` | `-i`, `-a` | Instala un paquete GitHub y registra su fuente |
| `install <paquete>` | `-i`, `-a` | Instala un paquete APT nativo |
| `install <owner/repo>@<tag>` | — | Instala una release específica |
| `search <consulta>` | `-s` | Busca en APT y GitHub |
| `info <owner/repo>` | `-f` | Muestra metadatos y assets compatibles |
| `inspect <owner/repo>` | `-I` | Inspecciona archivos y scripts de mantenimiento |
| `update` | `-v`, sin argumento | Comprueba actualizaciones |
| `upgrade` | `-u` | Aplica actualizaciones disponibles |
| `list` | `-l` | Lista fuentes registradas |
| `remove <paquete>` | `-r` | Purga (simulado y protegido) un paquete y elimina su registro |
| `pin <paquete>` | `-p` | Bloquea un paquete con APT |
| `unpin <paquete>` | `-n` | Libera un bloqueo APT |
| `stats` | `-S` | Muestra el estado de paquetes y cachés |
| `history` | — | Muestra las transacciones pasadas |
| `doctor` | — | Diagnostica dpkg, fuentes, caché y cuota |
| `token [PAT]` | `-t` | Configura un token GitHub |
| `clean` | `-c` | Limpia cachés compatibles |
| `help` | `-h` | Muestra la ayuda |

Añade `--dry-run` o `-d` a los comandos compatibles para previsualizar acciones. Añade `--yes` o `-y` a los flujos compatibles para aceptar confirmaciones de forma no interactiva. Añade `--json` para la API JSON esquema 1 (`--jsonl` con `search` para transmitir resultados NDJSON). El soporte depende del comando: consulta `dbp help`.

## Seguridad y confianza

- **Repositorio APT:** los paquetes se distribuyen mediante un repositorio firmado. El instalador fija la huella primaria GPG esperada antes de confiar en la clave.
- El repositorio APT de Debup queda fijado por debajo de la prioridad de Debian (`Pin-Priority: 100`, `990` para `debup`) para no ocultar nunca un paquete Debian con el mismo nombre; los metadatos del repositorio llevan un `Valid-Until` acotado.
- **GitHub Releases:** debup verifica checksums SHA-256 compatibles. Un checksum detecta diferencias respecto al archivo publicado, pero por sí solo no autentica al editor.
- **Privilegios:** los scripts de mantenimiento Debian pueden ejecutarse como root. Inspecciona paquetes desconocidos con `dbp inspect`.
- **Transacciones APT:** debup simula las operaciones relevantes y rechaza planes peligrosos (eliminaciones inesperadas, paquetes esenciales o protegidos); utiliza `--no-remove` cuando corresponde.
- **Sin sandbox:** las aplicaciones se integran en el sistema anfitrión. debup no proporciona aislamiento como Flatpak.

## Publicación del repositorio APT

Las releases estables de GitHub llaman al workflow reutilizable de publicación APT después de construir el paquete Debian. Las pre-releases quedan excluidas. El workflow necesita el secreto `GPG_PRIVATE_KEY` y una huella de clave pública coincidente con la fijada por el instalador.

Debup 5.0.0 se publicó por esta vía y se validó de extremo a extremo: compilación de la release, repositorio firmado en GitHub Pages sirviendo 5.0.0 y actualización de cliente desde la serie experimental preservando fuentes, tokens y paquetes registrados.

## Compatibilidad

debup está diseñado para Debian y Ubuntu y sistemas derivados que utilicen APT y dpkg. El paquete debup es independiente de la arquitectura; la selección de binarios GitHub comprueba la arquitectura del equipo y los nombres de assets admitidos. La compatibilidad con otras distribuciones derivadas puede variar.

## Documentación y enlaces

- **[Guía completa en español](docs/GUIA_ES.md)** — instalación, comandos, configuración, seguridad y solución de problemas.
- [Guía en inglés](docs/USER_GUIDE.md)
- [Guide français](docs/GUIDE_FR.md)
- [Releases](https://github.com/Ruraam/debup/releases)
- [CI](https://github.com/Ruraam/debup/actions)
- [Problemas y sugerencias](https://github.com/Ruraam/debup/issues)

## Contribuir

Son bienvenidos los informes reproducibles, casos de prueba y pull requests centradas. Incluye la distribución, arquitectura, versión de debup y el comando/salida exactos al informar de un problema.

## Apoyar debup

Si debup te resulta útil, puedes dar una estrella al repositorio o compartirlo con usuarios de Debian y Ubuntu.

## Licencia

debup se distribuye bajo la [GNU General Public License v3.0](LICENSE).

<div align="center">

**Hecho para Debian. Conectado al upstream.** 🐧

</div>

## Proyectos relacionados

[URAAM](https://github.com/Ruraam/Uraam) · [Omnish](https://github.com/Ruraam/Omnish) · [ULPM](https://github.com/Ruraam/ulpm) · [BubbleOS](https://github.com/Ruraam/Bubbleos) · [BubbleWM](https://github.com/Ruraam/BubbleWM) · [BubbleTerm](https://github.com/Ruraam/BubbleTerm)

[Ruraam Technologies](https://ruraam.github.io/?v=2)
