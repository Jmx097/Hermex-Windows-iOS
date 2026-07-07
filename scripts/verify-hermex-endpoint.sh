#!/usr/bin/env bash
set -euo pipefail

if [ $# -lt 2 ]; then
  echo "Usage: $0 <public-origin> <password>"
  echo "Example: $0 https://example.com:4443 'super-secret-pass'"
  exit 1
fi

ORIGIN="$1"
PASSWORD="$2"
COOKIE_JAR="$(mktemp)"
trap 'rm -f "$COOKIE_JAR"' EXIT

echo "== health =="
curl -sS -i "$ORIGIN/health"

echo

echo "== auth status (pre-login) =="
curl -sS -i "$ORIGIN/api/auth/status"

echo

echo "== login =="
curl -sS -i -c "$COOKIE_JAR"   -X POST "$ORIGIN/api/auth/login"   -H 'Content-Type: application/json'   --data '{"password":"'"$PASSWORD"'"}'

echo

echo "== auth status (post-login) =="
curl -sS -i -b "$COOKIE_JAR" "$ORIGIN/api/auth/status"
