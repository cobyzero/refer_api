#!/usr/bin/env bash
set -euo pipefail

# Uso:
#   ./scripts/release.sh <VERSION> [--no-sync]
# Ejemplo:
#   ./scripts/release.sh 1.0.1
#   GH_TOKEN=ghp_xxx ./scripts/release.sh 1.0.1
#   ./scripts/release.sh 1.0.1 --no-sync

VERSION="${1:-}"
NO_SYNC="${2:-}"

if [[ -z "$VERSION" ]]; then
  echo "Uso: $0 <VERSION> [--no-sync]"
  echo "Ejemplo: $0 1.0.1"
  exit 1
fi

# Normaliza: quita 'v' inicial si viene como v1.0.1
VERSION="${VERSION#v}"

GH_USER="${GH_USER:-cobyzero}"
IMAGE_REPO="${IMAGE_REPO:-ghcr.io/${GH_USER}/refer-api}"
PLATFORM="${PLATFORM:-linux/amd64,linux/arm64}"
DEPLOY_REPO="${DEPLOY_REPO:-ABAL-SOFTWARE/ABAL-COMMERCE}"
DEPLOY_BRANCH="${DEPLOY_BRANCH:-main}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -n "${GH_TOKEN:-}" ]]; then
  echo ">> Autenticando en ghcr.io como ${GH_USER}..."
  echo "$GH_TOKEN" | docker login ghcr.io -u "$GH_USER" --password-stdin
fi

echo ">> Construyendo y subiendo ${IMAGE_REPO}:${VERSION} y :latest (${PLATFORM})..."
docker buildx build \
  --platform "$PLATFORM" \
  -t "${IMAGE_REPO}:${VERSION}" \
  -t "${IMAGE_REPO}:latest" \
  --push .

echo ">> Generando dist/refer-api-bundle/..."
rm -rf dist/refer-api-bundle
mkdir -p dist/refer-api-bundle/kratos
cp deploy/docker-compose.dist.yml dist/refer-api-bundle/docker-compose.yml
cp deploy/.env.dist.example dist/refer-api-bundle/.env.example
cp deploy/init-db.sql dist/refer-api-bundle/init-db.sql
cp deploy/README-INSTALL.md dist/refer-api-bundle/README.md
cp kratos/kratos.yml kratos/identity.schema.json dist/refer-api-bundle/kratos/
sed -i.bak \
  "s|^APP_IMAGE=.*|APP_IMAGE=${IMAGE_REPO}|; s|^APP_IMAGE_TAG=.*|APP_IMAGE_TAG=${VERSION}|" \
  dist/refer-api-bundle/.env.example && rm -f dist/refer-api-bundle/.env.example.bak

if [[ "$NO_SYNC" == "--no-sync" ]]; then
  echo ">> Listo (--no-sync). Imagen publicada: ${IMAGE_REPO}:${VERSION}"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [[ -n "${GH_TOKEN:-}" ]]; then
  REPO_URL="https://${GH_USER}:${GH_TOKEN}@github.com/${DEPLOY_REPO}.git"
else
  REPO_URL="https://github.com/${DEPLOY_REPO}.git"
fi

echo ">> Sincronizando backend/ en ${DEPLOY_REPO} (${DEPLOY_BRANCH})..."
git clone --depth 1 --branch "$DEPLOY_BRANCH" "$REPO_URL" "$TMP_DIR/repo"
mkdir -p "$TMP_DIR/repo/backend"
cp -R dist/refer-api-bundle/. "$TMP_DIR/repo/backend/"

cd "$TMP_DIR/repo"
if ! grep -q '^backend/\.env$' .gitignore 2>/dev/null; then
  printf "\n.env\nbackend/.env\n.DS_Store\n" >> .gitignore
fi

git add .gitignore backend/
if git diff --cached --quiet; then
  echo ">> Sin cambios en ${DEPLOY_REPO}/backend (ya estaba actualizado)."
else
  git commit -m "Release backend v${VERSION}"
  git push origin "$DEPLOY_BRANCH"
  echo ">> Actualizado ${DEPLOY_REPO}/backend con v${VERSION}."
fi

echo ">> Release v${VERSION} completado: ${IMAGE_REPO}:${VERSION}"
