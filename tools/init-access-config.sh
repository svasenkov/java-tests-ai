#!/bin/sh
set -eu

cd "$(CDPATH= cd "$(dirname "$0")/.." && pwd)"

usage() { printf "%s\n" "Usage: sh tools/init-access-config.sh [--config PATH]" >&2; exit 64; }
cfg="${QAGURU_CREDENTIALS:-$HOME/.config/qa-guru/credentials.yaml}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --config) shift; [ "$#" -gt 0 ] || usage; cfg=$1 ;;
    *) usage ;;
  esac
  shift
done

case "$cfg" in
  */../*|*/..) printf "%s\n" "BLOCKED: use an absolute credentials path without .." >&2; exit 69 ;;
  /*) ;;
  *) printf "%s\n" "BLOCKED: credentials path must be absolute and outside the repository - use --config or QAGURU_CREDENTIALS." >&2; exit 69 ;;
esac
if [ -L "$cfg" ]; then printf "%s\n" "BLOCKED: use the external file itself, not a symlink." >&2; exit 69; fi
# Resolve the nearest existing directory even when init still needs to create its children.
parent=$(dirname "$cfg")
while [ ! -d "$parent" ]; do parent=$(dirname "$parent"); done
parent=$(CDPATH= cd -P "$parent" && pwd -P); root=$(pwd -P)
while [ "$parent" != / ]; do
  if [ "$parent" = "$root" ] || [ -e "$parent/.git" ]; then
    printf "%s\n" "BLOCKED: credentials path is inside the repository - choose a path outside Git worktrees." >&2; exit 69
  fi
  parent=$(dirname "$parent")
done
src="docs/access/credentials.example.yaml"
[ -f "$src" ] || { printf "%s\n" "BLOCKED: $src missing - regenerate the harness or restore the template." >&2; exit 69; }
[ ! -e "$cfg" ] || { printf "BLOCKED: %s already exists - not overwriting it.\n" "$cfg" >&2; exit 69; }
umask 077
mkdir -p "$(dirname "$cfg")"
(set -C; cat "$src" > "$cfg")
printf "created %s\n" "$cfg"
printf "%s\n" "Fill it outside the repository; do not paste its values into chat, reports or project files."
