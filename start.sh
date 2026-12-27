#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(/usr/bin/time -p pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
BUILD_DIR="$PROJECT_DIR/dist"

/usr/bin/time -p mkdir -p "$BUILD_DIR"

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    /usr/bin/time -p npm ci --no-audit --no-fund
  else
    /usr/bin/time -p npm install --no-audit --no-fund
  fi
  if /usr/bin/time -p node -e 'process.exit(require(process.argv[1]).scripts?.build ? 0 : 1)' "$PROJECT_DIR/package.json"; then
    /usr/bin/time -p npm run build
    BUILD_DIR="$PROJECT_DIR/dist"
  else
    /usr/bin/time -p cp "$PROJECT_DIR/index.html" "$BUILD_DIR/index.html"
  fi
else
  /usr/bin/time -p cp "$PROJECT_DIR/index.html" "$BUILD_DIR/index.html"
fi

if [[ ! -f "$BUILD_DIR/index.html" ]]; then
  /usr/bin/time -p echo "Build output missing index.html: $BUILD_DIR" >&2
  exit 1
fi

/usr/bin/time -p mkdir -p "${OPENCODE_WEB_DIR:?}"
/usr/bin/time -p node -e 'const fs=require("node:fs"); fs.writeFileSync(process.argv[1], JSON.stringify({project:process.argv[2],directory:process.argv[3]}))' \
  "$OPENCODE_WEB_DIR/deployment-output.json" "$PROJECT_DIR" "$BUILD_DIR"

cd "$BUILD_DIR"
/usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
