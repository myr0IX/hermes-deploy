# hermes-deploy

Déploiement Docker de [Hermes Agent](https://hermes-agent.nousresearch.com) (Nous Research).

Tout se passe sur la machine qui héberge le conteneur : on clone ce repo dessus, on remplit `.env`, on lance. Ici, le homelab (voir le repo `HomeLab`).

## Prérequis

- Docker et `git` sur la machine
- Une clé API de modèle (Anthropic, OpenAI ou OpenRouter)
- Un relais HTTPS sur l'hôte vers la Webapp (voir « Accès depuis l'app Hermes »)
- Facultatif : Telegram sur ton téléphone

## Installation

```
git clone https://github.com/myr0IX/hermes-deploy.git
cd hermes-deploy
make setup          # assistant interactif : remplit .env
make start
make webapp         # règle la Webapp pour le relais, puis redémarre
make logs           # vérifier le démarrage
```

`make setup` pose les questions section par section et n'écrit `.env` qu'à la fin (Ctrl-C : rien n'est modifié) :

1. **Modèle** : Anthropic, OpenRouter ou OpenAI. Le lien vers la page de création de clé s'affiche, la clé collée est vérifiée auprès du fournisseur.
2. **Webapp** : identifiant et mot de passe de connexion depuis l'app Hermes (Entrée = mot de passe généré). Pas d'OAuth via Nous Portal.
3. **Telegram** (facultatif) : deux QR codes à scanner avec le téléphone. BotFather : envoyer `/newbot`, puis coller le token dans le terminal. Le nouveau bot : appuyer sur « Démarrer », ton user ID est détecté à partir de ce message.
4. **Accès distant** : l'adresse HTTPS du relais et le sous-réseau Docker dédié à Hermes. L'assistant en déduit l'adresse du conteneur (`HERMES_IP`), que le relais doit viser sur le port `9120`.
5. **Workspace** : le projet monté dans `/workspace`.

`HERMES_UID`/`HERMES_GID` et le secret de session de la Webapp sont posés automatiquement. Relancé, `make setup` propose de refaire chaque section déjà remplie ; ensuite `make restart` si Hermes tourne.

Le bot est créé par BotFather sur ton compte : il t'appartient entièrement, sans passer par le service d'onboarding de Nous (dont le bot gestionnaire garderait le droit de relire et de révoquer le token). Pour refaire la section Telegram sur un bot déjà utilisé par Hermes, faire d'abord `make stop`.

## Mises à jour

`make update` — `git pull` + pull de l'image + redémarrage. `data/` et `.env` sont gitignored, ils ne bougent pas.

L'image étant épinglée, `update` ne change pas de version tant que le tag n'est pas bumpé dans `docker-compose.yml`.

## Accès depuis l'app Hermes

La passerelle sert la Webapp (Hermes Desktop dans le navigateur, qui remplace l'ancien dashboard) sur le port `9120` du conteneur. Aucun port n'est publié : un relais HTTPS tourne sur l'hôte, écoute sur une adresse privée (VPN) et vise `HERMES_IP:9120`. Il ne fait pas partie de ce repo.

`make webapp` écrit dans `data/config.yaml` : `webapp.enabled`, `webapp.host 0.0.0.0` (obligatoire dans un conteneur), `webapp.port 9120`, `webapp.public_url` (l'adresse du relais) et `dashboard.trusted_proxies` (l'adresse d'où arrive le relais, la passerelle du sous-réseau). Tout process de l'hôte qui joint `HERMES_IP:9120` arrive par cette même adresse et pourrait falsifier `X-Forwarded-For` : le pare-feu de l'hôte doit réserver ce port au seul compte du relais. Après un changement de la section « Accès distant » : `make restart`, puis `make webapp`.

Dans l'app Hermes : **Réglages → Machines → Add connection → Remote machine**, l'adresse du relais, puis **Sign in** avec l'identifiant de la section Webapp. **Test** doit répondre « Reachable ». Les agents se créent ensuite avec le bouton **+** ; ils tournent tous dans ce conteneur, chacun avec sa passerelle supervisée.

Bot Telegram d'un nouvel agent : créer le bot avec BotFather et coller son token dans **Messaging** de cet agent. **Ne pas utiliser « Create with QR »**, qui passe par le service d'onboarding de Nous. Le bot de l'agent par défaut se règle avec `make setup`, pas depuis l'app.

L'API OpenAI-compatible n'est pas exposée. Pour l'activer : `API_SERVER_ENABLED=true`, `API_SERVER_HOST=0.0.0.0`, `API_SERVER_KEY` dans `.env`, et publier `127.0.0.1:8642:8642` dans le compose.

## Cibles `make`

| Cible      | Effet                                          |
| ---------- | ---------------------------------------------- |
| `setup`    | crée `data/`, `workspace/`, remplit `.env`     |
| `start`    | démarre le conteneur                           |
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

- `TELEGRAM_ALLOWED_USERS` attend l'ID de **ton compte humain**, pas le préfixe numérique du token du bot (`123456789:ABC...` → `123456789` est l'ID du bot, mauvaise valeur). Symptôme : le bot ignore tous les messages. `make setup` le détecte correctement ; à surveiller seulement en remplissant à la main.
- Compose interprète les `$` des valeurs de `.env` non entourées d'apostrophes : un mot de passe `ab$cd` deviendrait `ab`. `make setup` écrit tout entre apostrophes ; en éditant à la main, faire pareil.
- **Ne pas lancer `hermes gateway setup`** dans le conteneur : l'assistant écrit dans `/opt/data/.env`, qui est rechargé par-dessus l'environnement du compose et masquerait silencieusement ce `.env`. Tout se configure ici.
- La Webapp n'est **pas** joignable à `http://<ip-serveur>:9120` — c'est volontaire, passer par le relais.
- `data/` contient les clés API, les sessions et la mémoire de l'agent : gitignored, jamais commité.
- Avec une clé OpenAI ou OpenRouter seule, le modèle par défaut (`anthropic/claude-opus-4.6`) ne conviendra pas : ajuster `model` dans `data/config.yaml` après le premier lancement.
