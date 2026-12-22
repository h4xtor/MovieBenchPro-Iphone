// Tiny static server for Playwright only. Serves the repository root so the
// app lives at /pwa/ and the generated clips live at /fixtures/.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(here, '..', '..');
const fixturesDir = process.env.MBP_FIXTURES_DIR
  ? path.resolve(process.env.MBP_FIXTURES_DIR)
  : path.join(repoRoot, 'fixtures');
const port = Number(process.env.PORT) || 4173;

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.webmanifest': 'application/manifest+json; charset=utf-8',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.mp4': 'video/mp4',
  '.mov': 'video/quicktime',
  '.m4v': 'video/x-m4v',
  '.webm': 'video/webm',
  '.m3u8': 'application/vnd.apple.mpegurl',
  '.vtt': 'text/vtt; charset=utf-8',
  '.srt': 'text/plain; charset=utf-8',
};

function resolvePath(urlPath) {
  let decoded;
  try {
    decoded = decodeURIComponent(urlPath.split('?')[0].split('#')[0]);
  } catch {
    return null;
  }
  const normalized = path.normalize(decoded).replace(/^([/\\])+/, '');
  if (normalized.startsWith('..')) return null;
  if (normalized === 'fixtures' || normalized.startsWith(`fixtures${path.sep}`)) {
    const rest = normalized.slice('fixtures'.length).replace(/^[/\\]/, '');
    return path.resolve(fixturesDir, rest);
  }
  return path.resolve(repoRoot, normalized);
}

const server = http.createServer((request, response) => {
  const filePath = resolvePath(request.url || '/');
  if (!filePath) {
    response.writeHead(400).end('Bad request');
    return;
  }
  fs.stat(filePath, (error, stats) => {
    if (stats?.isDirectory()) {
      const index = path.join(filePath, 'index.html');
      fs.stat(index, (indexError, indexStats) => {
        if (indexError || !indexStats.isFile()) {
          response.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('Ikke fundet');
          return;
        }
        const indexType = MIME['.html'];
        response.writeHead(200, {
          'Content-Type': indexType,
          'Content-Length': indexStats.size,
          'Cache-Control': 'no-store',
        });
        fs.createReadStream(index).pipe(response);
      });
      return;
    }
    if (error || !stats?.isFile()) {
      response.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('Ikke fundet');
      return;
    }
    const type = MIME[path.extname(filePath).toLowerCase()] || 'application/octet-stream';
    const headers = {
      'Content-Type': type,
      'Content-Length': stats.size,
      'Accept-Ranges': 'bytes',
      'Cache-Control': 'no-store',
    };
    if (request.method === 'HEAD') {
      response.writeHead(200, headers).end();
      return;
    }
    const range = request.headers.range;
    if (range) {
      const match = /bytes=(\d*)-(\d*)/.exec(range);
      if (match) {
        const start = match[1] ? Number(match[1]) : 0;
        const end = match[2] ? Math.min(Number(match[2]), stats.size - 1) : stats.size - 1;
        if (start <= end && start < stats.size) {
          response.writeHead(206, {
            ...headers,
            'Content-Length': end - start + 1,
            'Content-Range': `bytes ${start}-${end}/${stats.size}`,
          });
          fs.createReadStream(filePath, { start, end }).pipe(response);
          return;
        }
      }
      response.writeHead(416, { 'Content-Range': `bytes */${stats.size}` }).end();
      return;
    }
    response.writeHead(200, headers);
    fs.createReadStream(filePath).pipe(response);
  });
});

server.listen(port, () => {
  console.log(`MovieBenchPro test server on http://localhost:${port}/pwa/`);
});
