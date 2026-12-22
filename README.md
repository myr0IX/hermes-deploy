# hermes-deploy

Déploiement Docker de [Hermes Agent](https://hermes-agent.nousresearch.com) (Nous Research).

Tout se passe sur la machine qui héberge le conteneur : on clone ce repo dessus, on lance. Ici, le homelab (voir le repo `HomeLab`).

## Prérequis

- Docker et `git` sur la machine
- Une clé API de modèle (Anthropic, OpenRouter…), à coller dans l'app Hermes
- Un relais HTTPS sur l'hôte vers la Webapp (voir « Accès depuis l'app Hermes »)

## Installation

```
git clone https://github.com/myr0IX/hermes-deploy.git
cd hermes-deploy
make start
make password       # mot de passe de connexion à la Webapp (identifiant : admin)
make webapp         # règle la Webapp pour le relais, puis redémarre
make logs           # vérifier le démarrage
```

Le reste se règle dans l'app Hermes, **agent par agent** (voir « Accès depuis l'app Hermes ») :

- **Clés des modèles** : « Fournisseurs et clés » de l'agent, puis choix du modèle. Un agent autre que `default` ne lit que ses propres clés, jamais l'environnement du conteneur : ne pas mettre de clé dans `.env`.
- **Bot Telegram** : créer le bot avec BotFather (`/newbot`) et coller son token dans **Messaging** de l'agent, avec l'ID de ton compte Telegram. **Ne pas utiliser « Create with QR »** : il passe par le service d'onboarding de Nous, dont le bot gestionnaire garde le droit de relire et de révoquer le token.

### Réglages facultatifs

Les valeurs par défaut sont celles du homelab. Pour en changer une, créer un `.env` à côté du compose :

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `WORKSPACE_PATH` | `./workspace` | projet monté dans `/workspace` |
| `HERMES_UID` / `HERMES_GID` | `1000` | propriétaire des fichiers de `data/` (`id -u`, `id -g`) |
| `WEBAPP_PUBLIC_URL` | `https://hermes.home.arpa:8744` | adresse HTTPS du relais |
| `HERMES_SUBNET` | `172.31.251.0/29` | sous-réseau Docker dédié |
| `HERMES_IP` | `172.31.251.2` | adresse du conteneur, visée par le relais |
| `WEBAPP_TRUSTED_PROXY` | `172.31.251.1` | passerelle du sous-réseau, d'où arrive le relais |
| `HERMES_VERSION` | `v1.0.0` | version de l'image |

Les trois adresses vont ensemble : changer le sous-réseau impose de changer les deux autres. Une variable `HERMES_DASHBOARD_BASIC_AUTH_*` présente dans `.env` (ancienne installation) passe avant `make password`.

## Mises à jour

`make update` — `git pull` + pull de l'image + redémarrage. `data/` et `.env` sont gitignored, ils ne bougent pas.

L'image étant épinglée, `update` ne change pas de version tant que le tag n'est pas bumpé dans `docker-compose.yml`.

## Accès depuis l'app Hermes

La passerelle sert la Webapp (Hermes Desktop dans le navigateur, qui remplace l'ancien dashboard) sur le port `9120` du conteneur. Aucun port n'est publié : un relais HTTPS tourne sur l'hôte, écoute sur une adresse privée (VPN) et vise `HERMES_IP:9120`. Il ne fait pas partie de ce repo.

`make webapp` écrit dans `data/config.yaml` : `webapp.enabled`, `webapp.host 0.0.0.0` (obligatoire dans un conteneur), `webapp.port 9120`, `webapp.public_url` (l'adresse du relais) et `dashboard.trusted_proxies` (l'adresse d'où arrive le relais, la passerelle du sous-réseau). Tout process de l'hôte qui joint `HERMES_IP:9120` arrive par cette même adresse et pourrait falsifier `X-Forwarded-For` : le pare-feu de l'hôte doit réserver ce port au seul compte du relais. Après un changement d'adresse dans `.env` : `make restart`, puis `make webapp`.

Dans l'app Hermes : **Réglages → Machines → Add connection → Remote machine**, l'adresse du relais, puis **Sign in** avec l'identifiant `admin` et le mot de passe choisi. **Test** doit répondre « Reachable ». Les agents se créent ensuite avec le bouton **+** ; ils tournent tous dans ce conteneur, chacun avec sa passerelle supervisée.

L'API OpenAI-compatible n'est pas exposée. Pour l'activer : `API_SERVER_ENABLED=true`, `API_SERVER_HOST=0.0.0.0`, `API_SERVER_KEY` dans `.env`, et publier `127.0.0.1:8642:8642` dans le compose.

## Cibles `make`

| Cible      | Effet                                          |
| ---------- | ---------------------------------------------- |
| `start`    | crée `data/` et `workspace/`, démarre          |
| `password` | choisit le mot de passe de la Webapp           |
| `webapp`   | règle la Webapp pour le relais, redémarre      |
| `stop`     | arrête le conteneur                            |
| `restart`  | `stop` + `start`                               |
| `ps`       | état du conteneur                              |
| `logs`     | suit les logs                                  |
| `shell`    | shell dans le conteneur (utilisateur `hermes`) |
| `update`   | `git pull` + pull de l'image + redémarrage     |

## Choix de déploiement

**Aucun port publié.** Un port publié **contournerait `ufw`** : le DNAT posé par Docker et sa chaîne `FORWARD` sont évalués avant les chaînes d'`ufw`, donc un `deny incoming` ne s'appliquerait pas. Le relais HTTPS est un process de l'hôte : `ufw` le filtre normalement, et il joint le conteneur directement à son adresse sur le réseau `hermes_edge`.

**Réseau dédié `hermes_edge`**, sous-réseau et adresse fixes (`HERMES_SUBNET`, `HERMES_IP`, sans IPv6) : l'adresse visée par le relais ne change pas, et le pare-feu de l'hôte peut limiter ce sous-réseau à Internet.

**Version épinglée dans `docker-compose.yml`**, une seule fois : `${HERMES_VERSION:-v1.0.0}`. Pas de `:latest`. Pour changer de version : modifier le défaut, ou poser `HERMES_VERSION` dans `.env`.

**Pas de socket Docker monté.** Hermes sait déléguer l'exécution à des conteneurs (`TERMINAL_DOCKER_IMAGE`, `HERMES_DOCKER_BINARY`), ce qui imposerait de monter `/var/run/docker.sock` — soit root sur l'hôte depuis le conteneur. On reste sur l'exécution locale par défaut.

**`cap_drop: ALL` + six capabilities rendues.** Le conteneur démarre root (s6-overlay), chown le volume de données, puis bascule sur l'utilisateur `hermes` : `SETUID`/`SETGID` sont indispensables, `CHOWN`/`DAC_OVERRIDE`/`FOWNER` servent à la préparation du volume, `KILL` à l'arrêt propre. Le profil « drop ALL » sans exception de la doc sécurité concerne les sandbox lancées *par* Hermes, pas la passerelle.

**Plafond mémoire à 4 Go** (`deploy.resources.limits`), le homelab n'ayant que 7,6 Go à partager avec le reste des services. La doc recommande 2 à 4 Go, dont au moins 2 Go si l'outil navigateur est utilisé — d'où aussi `shm_size: 1g` (Chromium/Playwright).

## Pièges

- `TELEGRAM_ALLOWED_USERS` attend l'ID de **ton compte humain**, pas le préfixe numérique du token du bot (`123456789:ABC...` → `123456789` est l'ID du bot, mauvaise valeur). Symptôme : le bot ignore tous les messages.
- La Webapp n'est **pas** joignable à `http://<ip-serveur>:9120` — c'est volontaire, passer par le relais.
- `data/` contient les clés API, les sessions et la mémoire de l'agent : gitignored, jamais commité.
