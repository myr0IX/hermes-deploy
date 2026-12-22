.PHONY: start password webapp stop restart ps logs shell update help

help:
	@echo "Première fois : start → password → webapp"
	@echo ""
	@echo "  start    crée data/ et workspace/, démarre le conteneur"
	@echo "  password choisit le mot de passe de la Webapp (avant webapp)"
	@echo "  webapp   règle la Webapp pour le relais HTTPS (après start)"
	@echo "  stop     arrête le conteneur"
	@echo "  restart  stop + start"
	@echo "  ps       état du conteneur"
	@echo "  logs     suit les logs"
	@echo "  shell    shell dans le conteneur (utilisateur hermes)"
	@echo "  update   git pull + pull de l'image + redémarrage"

# data/ et workspace/ sont créés ici pour rester la propriété de l'utilisateur hôte.
start:
	@mkdir -p data workspace
	docker compose up -d

# Hermes stores a hash in data/config.yaml; `make webapp` restarts it to apply.
password:
	docker exec -it -u hermes hermes hermes webapp password --username admin

# Webapp settings live in data/config.yaml, written by Hermes itself; the
# values come from the container's environment (see docker-compose.yml).
webapp:
	docker exec -u hermes hermes sh -c '\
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
