#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
PROJECT_DIR="$(/usr/bin/time -p realpath "$PROJECT_DIR")"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "PORT must be numeric: $PORT" >&2; exit 1; }

# Install declared project dependencies when a package manifest is present.
if [[ -f package.json ]]; then
  /usr/bin/time -p npm install --no-audit --no-fund
fi

STATIC_DIR="$PROJECT_DIR"
if [[ -f package.json ]] && node -e 'process.exit(require("./package.json").scripts?.build ? 0 : 1)'; then
  /usr/bin/time -p npm run build
  if [[ -f "$PROJECT_DIR/dist/index.html" ]]; then
    STATIC_DIR="$PROJECT_DIR/dist"
  elif [[ -f "$PROJECT_DIR/build/index.html" ]]; then
    STATIC_DIR="$PROJECT_DIR/build"
  fi
fi
[[ -f "$STATIC_DIR/index.html" ]] || { echo "No static index.html in $STATIC_DIR" >&2; exit 1; }
STATIC_DIR="$(/usr/bin/time -p realpath "$STATIC_DIR")"

WEB_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
/usr/bin/time -p mkdir -p "$WEB_DIR"
/usr/bin/time -p node - "$PROJECT_DIR" "$STATIC_DIR" "$WEB_DIR/deployment-output.json" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const [project, directory, output] = process.argv.slice(2);
fs.writeFileSync(output, JSON.stringify({ project: path.resolve(project), directory: path.resolve(directory) }));
NODE

# Run the static server in the foreground so the controller can supervise it.
/usr/bin/time -p node - "$STATIC_DIR" "$PORT" <<'NODE'
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(process.argv[2]);
const port = Number(process.argv[3]);
const mime = { '.html':'text/html; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.css':'text/css; charset=utf-8', '.json':'application/json', '.svg':'image/svg+xml', '.png':'image/png', '.jpg':'image/jpeg', '.jpeg':'image/jpeg', '.webp':'image/webp', '.ico':'image/x-icon' };
http.createServer((req, res) => {
  let pathname;
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname); }
  catch { res.writeHead(400).end('Bad request'); return; }
  let file = path.resolve(root, `.${pathname}`);
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return; }
  try {
    if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
    const body = fs.readFileSync(file);
    res.writeHead(200, { 'Content-Type': mime[path.extname(file).toLowerCase()] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    res.end(req.method === 'HEAD' ? undefined : body);
  } catch { res.writeHead(404).end('Not found'); }
}).listen(port, '0.0.0.0', () => console.log(`Serving ${root} on 0.0.0.0:${port}`));
NODE
