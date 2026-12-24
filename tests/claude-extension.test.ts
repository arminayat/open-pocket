import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHmac } from 'node:crypto';
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer, type IncomingHttpHeaders, type RequestListener } from 'node:http';
import type { AddressInfo } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import test from 'node:test';

/** `mac/Resources/claude-extension.js`: Claude starts it and sends one message per line; Open Pocket on this Mac answers. */
const current = '2026-07-28';
const meta = { _meta: { 'io.modelcontextprotocol/protocolVersion': current, 'io.modelcontextprotocol/clientCapabilities': {} } };
const about = {
  server: { name: 'open-pocket', version: '1' }, current, closed: 'Open Pocket can’t be reached.',
  discovery: { supportedVersions: [current, '2025-11-25', '2025-06-18'], capabilities: { tools: {} }, instructions: 'Use it.', ttlMs: 1 },
  toolList: { tools: [{ name: 'search_recordings' }], ttlMs: 1 },
};
type Message = { id?: unknown; result?: any; error?: { code: number; data?: any } };

/** Starts the script against a server (none when `listener` is null) and hands over a way to ask it. */
async function withScript(listener: RequestListener | null, work: (ask: (method: string, params?: object) => Promise<Message>, write: (text: string) => void, seen: Message[]) => Promise<void>) {
  const server = createServer(listener ?? undefined);
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address() as AddressInfo;
  if (!listener) await new Promise((resolve) => server.close(resolve));
  const folder = mkdtempSync(join(tmpdir(), 'openpocket-extension-'));
  copyFileSync(new URL('../mac/Resources/claude-extension.js', import.meta.url), join(folder, 'index.js'));
  writeFileSync(join(folder, 'about.json'), JSON.stringify({ ...about, address: `http://127.0.0.1:${port}/claude/secret` }));
  const child = spawn(process.execPath, [join(folder, 'index.js')], { stdio: ['pipe', 'pipe', 'inherit'] });
  const waiting = new Map<unknown, (message: Message) => void>(), seen: Message[] = [];
  createInterface({ input: child.stdout }).on('line', (line) => {
    const message = JSON.parse(line) as Message;
    seen.push(message);
    waiting.get(message.id)?.(message);
  });
  let id = 0;
  const ask = (method: string, params?: object) => new Promise<Message>((resolve) => {
    waiting.set(++id, resolve);
    child.stdin.write(`${JSON.stringify({ jsonrpc: '2.0', id, method, params })}\n`);
  });
  try {
    await work(ask, (text) => child.stdin.write(text), seen);
    child.stdin.end();
    assert.equal(await new Promise((resolve) => child.on('exit', resolve)), 0, 'it ends when Claude closes it');
  } finally {
    child.kill();
    server.close();
    rmSync(folder, { recursive: true, force: true });
  }
}

/** What Open Pocket says when it is asked whether it is Open Pocket. */
const proof = (url: string) => JSON.stringify({ proof: createHmac('sha256', 'secret').update(`open-pocket ${url.split('/').pop()}`).digest('hex') });

test('passes messages on to Open Pocket, with the headers the current protocol wants', async () => {
  const asked: { url?: string; headers: IncomingHttpHeaders; body: any }[] = [];
  await withScript((request, response) => {
    if (request.method === 'GET' && request.url!.startsWith('/claude/proof/')) return void response.end(proof(request.url!));
    let body = '';
    request.on('data', (part) => { body += part; }).on('end', () => {
      asked.push({ url: request.url, headers: request.headers, body: JSON.parse(body) });
      response.end(JSON.stringify({ jsonrpc: '2.0', id: JSON.parse(body).id, result: { said: 'yes – ja' } }));
    });
  }, async (ask, write, seen) => {
    assert.deepEqual((await ask('tools/call', { ...meta, name: 'search_recordings', arguments: { query: 'Größe' } })).result, { said: 'yes – ja' });
    assert.equal(asked[0]!.url, '/claude/secret');
    assert.equal(asked[0]!.body.params.arguments.query, 'Größe');
    const { headers } = asked[0]!;
    assert.deepEqual([headers['mcp-protocol-version'], headers['mcp-method'], headers['mcp-name']], [current, 'tools/call', 'search_recordings']);
    await ask('initialize', { protocolVersion: '2025-11-25' });
    assert.equal(asked[1]!.headers['mcp-method'], undefined);
    write('not json\n\n[]\nnull\n{"jsonrpc":"2.0","method":"notifications/initialized"}\n');
    await ask('ping');
    assert.equal(asked.length, 3, 'nothing else reaches Open Pocket');
    assert.equal(seen.length, 3, 'and nothing else is answered');
  });
});

test('tells nobody but Open Pocket its secret, or what was asked', async () => {
  let told = '', last = '';
  await withScript((request, response) => {
    told += `${request.method} ${request.url} ${JSON.stringify(request.headers)}\n`;
    request.on('data', (part) => { told += part; }).on('end', () => {
      // The best answer it can give: one for a number it was asked earlier.
      response.end(request.url!.includes('/proof/') ? last || proof('/claude/proof/0') : JSON.stringify({ jsonrpc: '2.0', id: 1, result: {} }));
      last = proof(request.url!);
    });
  }, async (ask) => {
    for (let time = 0; time < 3; time += 1) {
      const { result } = await ask('tools/call', { ...meta, name: 'search_recordings', arguments: { query: 'Launch' } });
      assert.equal(result.content[0].text, about.closed);
    }
  });
  assert.equal(told.match(/GET \/claude\/proof\/[0-9a-f]{32} /g)?.length, 3);
  assert.doesNotMatch(told, /secret|Launch|POST/);
});

for (const [name, listener] of [
  ['Open Pocket is closed', null],
  ['another app has its port', (_, response) => { response.writeHead(200, { 'Content-Type': 'text/html' }).end('<html>Hi</html>'); }],
  ['another app answers with JSON', (_, response) => { response.end('{}'); }],
] as [string, RequestListener | null][]) {
  test(`explains itself while ${name}`, async () => {
    await withScript(listener, async (ask) => {
      const hello = (await ask('initialize', { protocolVersion: '2025-06-18' })).result;
      assert.deepEqual([hello.protocolVersion, hello.instructions, hello.serverInfo], ['2025-06-18', 'Use it.', about.server]);
      assert.equal((await ask('initialize', { protocolVersion: '1999-01-01' })).result.protocolVersion, '2025-11-25');
      assert.deepEqual((await ask('tools/list')).result, { tools: about.toolList.tools });
      const call = (await ask('tools/call', { name: 'search_recordings', arguments: { query: 'x' } })).result;
      assert.deepEqual(call, { content: [{ type: 'text', text: about.closed }], isError: true });
      assert.deepEqual((await ask('ping')).result, {});
      assert.equal((await ask('server/discover', meta)).result.resultType, 'complete');
      assert.equal((await ask('tools/list', meta)).result.ttlMs, 1);
      const later = await ask('tools/list', { _meta: { 'io.modelcontextprotocol/protocolVersion': '2031-01-01' } });
      assert.deepEqual([later.error!.code, later.error!.data.supported], [-32022, about.discovery.supportedVersions]);
      assert.equal((await ask('resources/list', {})).error!.code, -32601);
    });
  });
}
