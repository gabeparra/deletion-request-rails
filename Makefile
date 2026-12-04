COMPOSE ?= $(shell if docker info >/dev/null 2>&1; then echo "docker compose"; else echo "podman compose"; fi)
export COMPOSE
.PHONY: test up down

test:
	python3 scripts/verify.py

up:
	$(COMPOSE) build web worker
	$(COMPOSE) up -d --wait db
	$(COMPOSE) run --rm --no-deps web bin/rails db:prepare
	$(COMPOSE) up -d --wait web worker

down:
	$(COMPOSE) down
