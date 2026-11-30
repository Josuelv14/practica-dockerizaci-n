#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

git -C "$ROOT" clone . "$TMP/repo"
cd "$TMP/repo"
if [[ ! -f .env.example && -f sistema-pedidos-distribuidos-main/.env.example ]]; then
  cd sistema-pedidos-distribuidos-main
fi
cp -n .env.example .env
docker compose up -d --build
docker compose ps
