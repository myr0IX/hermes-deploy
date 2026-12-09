.PHONY: setup start webapp stop restart ps logs shell update help

help:
	@echo "Première fois : setup → start → webapp"
	@echo ""
	@echo "  setup    assistant interactif : crée data/, workspace/ et remplit .env"
	@echo "  start    démarre le conteneur"
	@echo "  webapp   règle la Webapp pour le relais HTTPS (après start)"
	@echo "  stop     arrête le conteneur"
	@echo "  restart  stop + start"
	@echo "  ps       état du conteneur"
	@echo "  logs     suit les logs"
	@echo "  shell    shell dans le conteneur (utilisateur hermes)"
	@echo "  update   git pull + pull de l'image + redémarrage"

# data/ et workspace/ sont créés ici pour rester la propriété de l'utilisateur
# hôte, et pour que .env soit en place avant le premier `up`.
# The wizard runs inside the Hermes image: python, httpx and qrcode ship with it.
# Plain `docker run`, because Compose refuses to start before the wizard has
# written HERMES_SUBNET and HERMES_IP. The documentation-range placeholders only
# let Compose print the image name; no network or container is created. Once
# `make start` has created hermes_edge, the wizard runs on it, like Hermes.
setup:
	@mkdir -p data workspace
	@cp -n .env.example .env 2>/dev/null || true
	@image=$$(HERMES_SUBNET=192.0.2.0/29 HERMES_IP=192.0.2.2 docker compose config --images) || exit 1; \
		network=bridge; docker network inspect hermes_edge >/dev/null 2>&1 && network=hermes_edge; \
		docker run --rm -it --network "$$network" -u "$$(id -u):$$(id -g)" --cap-drop ALL \
		--security-opt no-new-privileges -v "$(CURDIR):/repo" \
		--entrypoint /opt/hermes/.venv/bin/python "$$image" /repo/scripts/configure.py

start:
	docker compose up -d

# Webapp settings live in data/config.yaml, written by Hermes itself; the
# values come from .env through the container's environment.
webapp:
	docker exec -u hermes hermes sh -c '\
		: "$${WEBAPP_PUBLIC_URL:?lance make setup}" "$${WEBAPP_TRUSTED_PROXY:?lance make setup}" && \
		hermes config set webapp.enabled true && \
		hermes config set webapp.host 0.0.0.0 && \
		hermes config set webapp.port 9120 && \
		hermes config set webapp.public_url "$$WEBAPP_PUBLIC_URL" && \
		hermes config set dashboard.trusted_proxies "[\"$$WEBAPP_TRUSTED_PROXY\"]"'
	docker compose restart hermes

stop:
	docker compose down

restart: stop start

ps:
	docker compose ps

logs:
	docker compose logs -f hermes

# -u hermes : en root, tout fichier créé sous /opt/data casse la passerelle.
shell:
	docker exec -it -u hermes hermes bash

update:
	git pull --ff-only
	docker compose pull
	docker compose up -d
