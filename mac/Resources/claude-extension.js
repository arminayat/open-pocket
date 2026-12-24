// Open Pocket in the Claude app. Claude starts this script and sends one message per line; each goes on to Open Pocket on
// this Mac, which has the recordings. Nothing is kept here. `ClaudeExtension.swift` puts it into the extension.
'use strict';
const { createHmac, randomBytes } = require('node:crypto');
const { readFileSync } = require('node:fs');
const http = require('node:http');
const { join } = require('node:path');
const { createInterface } = require('node:readline');

/** The address, and what doesn’t change: the server, its tools, and what to say while Open Pocket isn’t open. */
const about = JSON.parse(readFileSync(join(__dirname, 'about.json'), 'utf8'));
const [app, secret] = new URL(about.address).pathname.split('/').slice(1);

const modern = (message) => message.params?._meta?.['io.modelcontextprotocol/protocolVersion'];

function header(value) {
  return /^[\x21-\x7e](?:[\x20-\x7e]*[\x21-\x7e])?$/.test(value) ? value : `=?base64?${Buffer.from(value).toString('base64')}?=`;
}

/** The JSON answer of whatever listens there. */
function send(path, options, body) {
  return new Promise((resolve, reject) => {
    const request = http.request(new URL(path, about.address), options, (response) => {
      const parts = [];
      response.on('data', (part) => parts.push(part));
      response.on('error', reject);
      response.on('end', () => { try { resolve(JSON.parse(Buffer.concat(parts).toString('utf8'))); } catch (error) { reject(error); } });
    });
    request.on('timeout', () => request.destroy(new Error('No answer')));
    request.on('error', reject);
    request.end(body);
  });
}

async function ask(line, message) {
  // While Open Pocket is closed, another app may have taken its port. Whoever listens there first has to show that they know
  // the secret in the address, so nobody else ever gets to see it.
  const number = randomBytes(16).toString('hex');
  const { proof } = await send(`/${app}/proof/${number}`, { timeout: 10_000 });
  if (proof !== createHmac('sha256', secret).update(`open-pocket ${number}`).digest('hex')) throw new Error('Not Open Pocket');
  const headers = { 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream', 'Content-Length': Buffer.byteLength(line) };
  if (modern(message)) {
    headers['MCP-Protocol-Version'] = header(modern(message));
    headers['Mcp-Method'] = header(message.method);
    if (typeof message.params.name === 'string') headers['Mcp-Name'] = header(message.params.name);
  }
  const reply = await send(about.address, { method: 'POST', headers, timeout: 50_000 }, line);
  if (reply.jsonrpc !== '2.0' || !(reply.result || reply.error)) throw new Error('Not an answer');
  return reply;
}

/** Without Open Pocket: Claude still learns what there is, and why it can’t be used right now. */
function alone(message) {
  const { id, method, params } = message;
  const result = (value) => ({ jsonrpc: '2.0', id, result: value });
  const current = (value) => result({ resultType: 'complete', ...value, _meta: { 'io.modelcontextprotocol/serverInfo': about.server } });
  const failure = (code, text, data) => ({ jsonrpc: '2.0', id, error: { code, message: text, data } });
  const version = modern(message);
  if (version && version !== about.current) {
    return failure(-32022, 'Unsupported protocol version', { supported: about.discovery.supportedVersions, requested: version });
  }
  const answer = version ? current : result;
  if (method === 'tools/list') return answer(version ? about.toolList : { tools: about.toolList.tools });
  if (method === 'tools/call') return answer({ content: [{ type: 'text', text: about.closed }], isError: true });
  if (method === 'server/discover' && version) return current(about.discovery);
  if (method === 'ping' && !version) return result({});
  if (method === 'initialize' && !version) {
    const known = about.discovery.supportedVersions.filter((name) => name !== about.current);
    return result({
      protocolVersion: known.includes(params?.protocolVersion) ? params.protocolVersion : known[0],
      capabilities: about.discovery.capabilities, serverInfo: about.server, instructions: about.discovery.instructions,
    });
  }
  return failure(-32601, `Method not found: ${method}`);
}

createInterface({ input: process.stdin }).on('line', async (line) => {
  let message;
  try { message = JSON.parse(line); } catch { return; }
  // Notifications aren’t answered, and Open Pocket has no use for them.
  if (!message || typeof message.method !== 'string' || message.id === undefined) return;
  const reply = await ask(line, message).catch(() => alone(message));
  process.stdout.write(`${JSON.stringify(reply)}\n`);
});
