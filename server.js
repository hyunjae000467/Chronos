const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = __dirname;
const DATA_DIR = path.join(ROOT, 'data');
const DATA_FILE = path.join(DATA_DIR, 'archive.json');
const SOURCE_DIR = path.join(ROOT, 'source');
const DATE_SCRIPT = path.join(ROOT, 'scripts', 'read-source-dates.ps1');
const RESULTS_SCRIPT = path.join(ROOT, 'scripts', 'read-xlsb-results.py');
const PYTHON = process.env.PYTHON || 'python.exe';
const PORT = Number(process.env.PORT || 4173);

fs.mkdirSync(DATA_DIR, { recursive: true });
if (!fs.existsSync(DATA_FILE)) {
  fs.writeFileSync(DATA_FILE, JSON.stringify({ periods: [] }, null, 2), 'utf8');
}
fs.mkdirSync(SOURCE_DIR, { recursive: true });

function runPowerShell(script, args = [], maxBuffer = 64 * 1024 * 1024) {
  const result = spawnSync('powershell.exe', ['-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script, ...args], {
    cwd: ROOT,
    encoding: 'utf8',
    windowsHide: true,
    maxBuffer
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error((result.stderr || 'PowerShell helper failed.').trim());
  return result.stdout.trim();
}

function runPython(script, args = [], maxBuffer = 128 * 1024 * 1024) {
  const result = spawnSync(PYTHON, [script, ...args], {
    cwd: ROOT,
    encoding: 'utf8',
    windowsHide: true,
    maxBuffer
  });
  if (result.error) {
    if (result.error.code === 'ENOENT') throw new Error('Python 3을 찾을 수 없습니다. Python을 설치하거나 PYTHON 환경 변수에 실행 파일 경로를 지정해 주세요.');
    throw result.error;
  }
  if (result.status !== 0) throw new Error((result.stderr || 'XLSB reader failed.').trim());
  return result.stdout.trim();
}

function getSourceFiles() {
  const raw = runPowerShell(DATE_SCRIPT, ['-Json']);
  const records = raw ? JSON.parse(raw) : [];
  const all = (Array.isArray(records) ? records : [records]).filter(x => x && x.File);
  const validDate = /^\d{4}-\d{2}-\d{2}$/;
  const list = all.filter(x => x.Date && validDate.test(x.Date));
  const skipped = all
    .filter(x => !x.Date || !validDate.test(x.Date))
    .map(x => ({ file: x.File, status: x.Status || '날짜를 읽을 수 없음' }));
  list.sort((a, b) => a.Date.localeCompare(b.Date) || a.File.localeCompare(b.File, 'ko'));
  const sequence = new Map();
  const files = list.map(item => {
    const year = Number(item.Date.slice(0, 4));
    const cutoff = `${year}-12-11`;
    const kind = item.Date < cutoff ? '가채점판' : '실채점판';
    const key = `${year}-${kind}`;
    const next = (sequence.get(key) || 0) + 1;
    sequence.set(key, next);
    return { file: item.File, date: item.Date, kind, number: next, label: `고속성장기 ${kind} ${next}차` };
  });
  return { files, skipped };
}

const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.json': 'application/json; charset=utf-8', '.ttf': 'font/ttf' };
function send(res, status, body, type = 'application/json; charset=utf-8') {
  res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store' });
  res.end(body);
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://${req.headers.host || '127.0.0.1'}`);
  if (url.pathname === '/api/archive' && req.method === 'GET') {
    try { return send(res, 200, fs.readFileSync(DATA_FILE, 'utf8').replace(/^\uFEFF/, '')); }
    catch { return send(res, 500, JSON.stringify({ error: 'Could not read archive file.' })); }
  }
  if (url.pathname === '/api/source-files' && req.method === 'GET') {
    try { return send(res, 200, JSON.stringify(getSourceFiles())); }
    catch (error) { return send(res, 500, JSON.stringify({ error: error.message || 'Could not scan source files.' })); }
  }
  if (url.pathname === '/api/source-import' && req.method === 'POST') {
    let body = '';
    req.on('data', chunk => {
      body += chunk;
      if (body.length > 1024 * 1024) req.destroy();
    });
    req.on('end', () => {
      try {
        const { file } = JSON.parse(body || '{}');
        if (typeof file !== 'string' || path.basename(file) !== file || !file.toLowerCase().endsWith('.xlsb')) throw new Error('Invalid source file.');
        const sourcePath = path.resolve(SOURCE_DIR, file);
        if (!sourcePath.startsWith(SOURCE_DIR + path.sep) || !fs.existsSync(sourcePath)) throw new Error('Source file not found.');
        const parsed = JSON.parse(runPython(RESULTS_SCRIPT, [sourcePath], 128 * 1024 * 1024));
        if (!parsed.ok) throw new Error(parsed.error || 'Could not read workbook results.');
        send(res, 200, JSON.stringify({ ...parsed, file }));
      } catch (error) {
        send(res, 500, JSON.stringify({ error: error.message || 'Could not read workbook results.' }));
      }
    });
    return;
  }
  if (url.pathname === '/api/archive' && req.method === 'PUT') {
    let body = '';
    req.on('data', chunk => {
      body += chunk;
      if (body.length > 80 * 1024 * 1024) { req.destroy(); }
    });
    req.on('end', () => {
      try {
        const parsed = JSON.parse(body);
        if (!parsed || !Array.isArray(parsed.periods)) throw new Error('Invalid archive shape.');
        const temp = DATA_FILE + '.tmp';
        fs.writeFileSync(temp, JSON.stringify(parsed, null, 2), 'utf8');
        fs.renameSync(temp, DATA_FILE);
        send(res, 200, JSON.stringify({ ok: true }));
      } catch (error) {
        send(res, 400, JSON.stringify({ error: error.message || 'Invalid JSON.' }));
      }
    });
    return;
  }
  if (req.method !== 'GET' && req.method !== 'HEAD') return send(res, 405, JSON.stringify({ error: 'Method not allowed.' }));
  const pathname = decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname);
  const target = path.resolve(ROOT, '.' + pathname);
  if (!target.startsWith(ROOT + path.sep) && target !== path.join(ROOT, 'index.html')) return send(res, 403, 'Forbidden', 'text/plain; charset=utf-8');
  fs.readFile(target, (error, data) => {
    if (error) return send(res, 404, 'Not found', 'text/plain; charset=utf-8');
    res.writeHead(200, { 'Content-Type': types[path.extname(target)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    if (req.method === 'HEAD') return res.end();
    res.end(data);
  });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`Admission archive running at http://127.0.0.1:${PORT}`);
  console.log(`Data file: ${DATA_FILE}`);
});
