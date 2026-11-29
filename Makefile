.PHONY: dev dev-docker build run watch help install-air up psql package release

AIR := $(HOME)/go/bin/air
VERSION ?= latest
PLATFORM ?= linux/amd64,linux/arm64
IMAGE_REPO ?= refer-api

help:
	@echo "Targets:"
	@echo "  make dev          - hot reload local con air (compila con CUALQUIER cambio .go/.html/.yaml)"
	@echo "  make dev-docker   - docker compose con watch (reconstruye imagen con cualquier cambio)"
	@echo "  make install-air  - instala air si no está"
	@echo "  make build        - compila binario ./tmp/main"
	@echo "  make run          - compila y ejecuta una vez"
	@echo "  make package      - genera paquete dist/ listo para enviar (solo imagen Docker, sin código)"
	@echo "  make release      - compila, publica versión en GHCR y actualiza backend/ en ABAL-COMMERCE (VERSION=1.0.1)"
	@echo "  Stack (Kratos + PG externa + R2):"
	@echo "  make up             - levanta Kratos (migra) + Go (espera healthy)"
	@echo "  make psql           - psql contra la PG externa (requiere DATABASE_URL)"

install-air:
	@if [ ! -x "$(AIR)" ]; then \
		echo ">> Instalando air-verse/air..."; \
		go install github.com/air-verse/air@latest; \
	fi
	@$(AIR) -v 2>&1 | grep -v "^$$" | head -n2

dev: install-air
	@echo ">> Hot reload con air (watch: .go, .html, .tpl, .yaml, .json) ..."
	@echo ">> Cualquier cambio en handlers/, models/, routes/, etc. -> recompila automático"
	$(AIR)

dev-docker:
	@echo ">> Docker Compose Watch - rebuild automático con cualquier cambio ..."
	docker compose watch

dev-docker-up:
	docker compose up --watch

build:
	go build -o ./tmp/main .

run: build
	./tmp/main

# --- Stack: Kratos + PG externa ---

up:
	docker compose up -d --wait kratos app
	docker compose ps

psql:
	@test -n "$(DATABASE_URL)" || (echo "DATABASE_URL requerido" && exit 1)
	psql "$(DATABASE_URL)"

package:
	@echo ">> Construyendo imagen Docker multi-arch $(IMAGE_REPO):$(VERSION) ($(PLATFORM))..."
	@if echo "$(IMAGE_REPO)" | grep -q "/"; then \
		docker buildx build --platform $(PLATFORM) -t $(IMAGE_REPO):$(VERSION) -t $(IMAGE_REPO):latest --push .; \
	else \
		docker buildx build --platform linux/amd64 -t $(IMAGE_REPO):$(VERSION) --load .; \
	fi
	@rm -rf dist/refer-api-bundle
	@mkdir -p dist/refer-api-bundle/kratos
	@cp deploy/docker-compose.dist.yml dist/refer-api-bundle/docker-compose.yml
	@cp deploy/.env.dist.example dist/refer-api-bundle/.env.example
	@cp deploy/init-db.sql dist/refer-api-bundle/init-db.sql
	@cp deploy/README-INSTALL.md dist/refer-api-bundle/README.md
	@cp kratos/kratos.yml kratos/identity.schema.json dist/refer-api-bundle/kratos/
	@sed -i.bak 's|^APP_IMAGE=.*|APP_IMAGE=$(IMAGE_REPO)|; s|^APP_IMAGE_TAG=.*|APP_IMAGE_TAG=$(VERSION)|' dist/refer-api-bundle/.env.example && rm -f dist/refer-api-bundle/.env.example.bak
	@echo ">> Listo (sin comprimir) en: dist/refer-api-bundle/"

release:
	@test -n "$(VERSION)" || (echo "Uso: make release VERSION=1.0.1" && exit 1)
	./scripts/release.sh "$(VERSION)"
