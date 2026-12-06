#!/usr/bin/env bash
# =============================================================================
# build-volla-ui.sh — (re)construit l'IHM web de Volla Messages (Relay) pour
# hello-holo, depuis les sources (il n'existe pas de .webhapp publié).
#
# Contrairement aux autres hApps (KanDo…), Volla ne fournit qu'un .happ (backend)
# + des installeurs Tauri desktop. Son UI (SvelteKit) doit être buildée depuis les
# sources, avec trois retouches (patch versionné apps/volla-ui.patch) :
#   1) app.html      : retrait du stub `WebAssembly.instantiate` (hack Tauri/webkit
#                      qui casse le hashing WASM de @holochain/client en navigateur) ;
#   2) +layout.svelte: bootstrap "navigateur nu" (admin→token→app ws + autorisation
#                      de signature de toutes les cellules) au lieu du Launcher ;
#   3) RelayClient.ts: autorisation de signature à la création de chaque clone cell
#                      (une conversation = une clone cell).
#
# Résultat : apps/volla-ui/ (servi par le sidecar nginx `volla-ui` sur :4006).
# IDEMPOTENT : ne rebuild pas si apps/volla-ui/.built existe (--force pour forcer).
# =============================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

REPO="https://github.com/holochain-apps/volla-messages.git"
REF="3a7dd3b8bfcb8eadb86ddcd952c08bffb20c4ae6"   # commit épinglé (UI v0.9.0)
PATCH="$ROOT/apps/volla-ui.patch"
OUT="$ROOT/apps/volla-ui"
BUILD="$ROOT/apps/.volla-build"                   # dossier de build (gitignore)
NODE_IMG="node:20"

log(){ printf '\n\033[1;35m[volla-ui]\033[0m %s\n' "$*"; }

if [[ "${1:-}" != "--force" && -f "$OUT/.built" ]]; then
  log "IHM déjà construite ($OUT). --force pour reconstruire."
  exit 0
fi

command -v docker >/dev/null 2>&1 || { echo "docker requis" >&2; exit 1; }
command -v git    >/dev/null 2>&1 || { echo "git requis" >&2; exit 1; }

log "Clone de volla-messages au commit épinglé $REF"
rm -rf "$BUILD"
git clone --quiet "$REPO" "$BUILD"
git -C "$BUILD" checkout --quiet "$REF"

log "Application du patch hello-holo (navigateur nu + signature)"
git -C "$BUILD" apply "$PATCH"

log "Build de l'UI (npm ci au root du monorepo + npm run package)"
docker run --rm -v "$BUILD":/work -w /work "$NODE_IMG" \
  bash -lc "npm ci && cd ui && npm run package"

log "Publication dans $OUT"
# On VIDE le dossier sans le supprimer (find -delete), puis on copie le CONTENU
# du build dedans. Préserver l'inode de $OUT est indispensable : s'il est déjà
# bind-monté dans le sidecar nginx (rebuild « à chaud »), un rm -rf + recréation
# donnerait un nouvel inode et rendrait le mount obsolète (403 / fichier absent
# dans le conteneur jusqu'à redémarrage).
mkdir -p "$OUT"
find "$OUT" -mindepth 1 -delete
cp -R "$BUILD/ui/build/." "$OUT/"
touch "$OUT/.built"

rm -rf "$BUILD"
log "Terminé → servi par le sidecar nginx 'volla-ui' sur http://localhost:4006"
