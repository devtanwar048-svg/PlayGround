#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "$0")" && pwd)}"
STATIC_DIR="$PROJECT_DIR/public"
PORT="${PORT:-3000}"
OPENCODE_WEB_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"

cd "$PROJECT_DIR"
/usr/bin/time -p pwd >/dev/null
/usr/bin/time -p /usr/bin/mkdir -p "$OPENCODE_WEB_DIR"
/usr/bin/time -p /usr/bin/test -f "$STATIC_DIR/index.html"

# This is a dependency-free static project. If a package manifest is added later,
# install its dependencies and run its build script before publishing its output.
if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    /usr/bin/time -p npm ci --no-audit --no-fund
  else
    /usr/bin/time -p npm install --no-audit --no-fund
  fi
  if /usr/bin/time -p npm run | /usr/bin/grep -qE '(^|[[:space:]])build([[:space:]]|$)'; then
    /usr/bin/time -p npm run build
    STATIC_DIR="$PROJECT_DIR/dist"
    /usr/bin/time -p /usr/bin/test -f "$STATIC_DIR/index.html"
  fi
fi

/usr/bin/time -p /usr/bin/printf '{"project":"%s","directory":"%s"}\n' "$PROJECT_DIR" "$STATIC_DIR" > "$OPENCODE_WEB_DIR/deployment-output.json"
/usr/bin/time -p /usr/bin/printf 'Serving %s on port %s\n' "$STATIC_DIR" "$PORT"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$STATIC_DIR"
