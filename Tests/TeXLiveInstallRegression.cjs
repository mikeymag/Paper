// Runs the installed VSIX against real rtex, optionally relaying to an open Paper.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const net = require('node:net');
const Module = require('node:module');
const paperPort = Number(process.env.PAPER_REGRESSION_PORT || 0);

const [extensionDir, globalStorage] = process.argv.slice(2);
if (!extensionDir || !globalStorage) throw Error('Usage: node Tests/TeXLiveInstallRegression.cjs INSTALLED_EXTENSION_DIR VSCODE_GLOBAL_STORAGE');
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'paper-live-install.'));
const project = path.join(work, 'document with spaces');
fs.mkdirSync(project);
const file = path.join(project, 'paper.tex');
const otherFile = path.join(project, 'second.tex');
const inclusion = path.join(project, 'part.tex');
const source = '\\documentclass{ctexart}\n\\begin{document}\n中文内容，测试光标和公式 $a+b=c$。\n\\newpage\n\\input{part}\n\\end{document}\n';
const partText = '第二页，春风又绿江南岸。\n';
fs.writeFileSync(file, source);
fs.writeFileSync(inclusion, '% !TEX root = paper.tex\n' + partText);
fs.writeFileSync(otherFile, '\\documentclass{article}\n\\begin{document}\nAnother independent preview.\n\\end{document}\n');
let text = source;
let sourcePart = fs.readFileSync(inclusion, 'utf8');
const uri = fsPath => ({ fsPath, scheme: 'file', toString: () => fsPath });
const dispose = () => {};
const event = () => ({ dispose });
class Emitter {
    constructor() { this.handlers = new Set(); }
    event = fn => { this.handlers.add(fn); return { dispose: () => this.handlers.delete(fn) }; };
    fire(value) { for (const fn of this.handlers) fn(value); }
    dispose() { this.handlers.clear(); }
}
function makeDoc(fileName, getText) {
    return {
        getText, fileName, uri: uri(fileName), version: 1,
        get lineCount() { return getText().split('\n').length; },
        lineAt(line) { const row = getText().split('\n')[line]; return { text: row, range: { end: { line, character: row.length } }, firstNonWhitespaceCharacterIndex: row.search(/\S/) }; },
        offsetAt({ line, character }) { return getText().split('\n').slice(0, line).reduce((n, row) => n + row.length + 1, character); },
        positionAt(offset) { const lines = getText().slice(0, offset).split('\n'); return { line: lines.length - 1, character: lines.at(-1).length }; },
    };
}
const doc = makeDoc(file, () => text);
const part = makeDoc(inclusion, () => sourcePart);
const other = makeDoc(otherFile, () => fs.readFileSync(otherFile, 'utf8'));
const docs = [doc, part, other];
const editorFor = document => ({ document, selection: { active: { line: 2, character: 4 } }, selections: [{}], revealRange() {} });
const changed = new Emitter(), selection = new Emitter();
const commands = new Map(), log = [], notices = [], packets = [], sockets = new Set();
let revealed;
const vscode = {
    EventEmitter: Emitter, Uri: { file: uri, joinPath: (base, name) => uri(path.join(base.fsPath, name)) },
    ThemeColor: class {}, Position: class { constructor(line, character) { Object.assign(this, { line, character }); } },
    Selection: class { constructor(active) { this.active = active; } }, Range: class {}, RelativePattern: class {},
    ViewColumn: { One: 1 }, TextEditorRevealType: { InCenterIfOutsideViewport: 1 },
    workspace: {
    isTrusted: true, textDocuments: docs, getConfiguration: name => ({ get: (key, fallback) =>
        name === 'paperRtex' && key === 'application' ? path.join(work, 'missing', 'Paper.app') : fallback }),
        getWorkspaceFolder: () => ({ uri: uri(project) }), findFiles: async () => docs.map(d => d.uri),
        openTextDocument: async value => docs.find(d => d.fileName === value.fsPath),
        onDidChangeTextDocument: changed.event, onDidOpenTextDocument: event, onDidCloseTextDocument: event,
        onDidChangeConfiguration: event,
        createFileSystemWatcher: () => ({ dispose, onDidChange: event, onDidCreate: event, onDidDelete: event }),
    },
    languages: { createDiagnosticCollection: () => ({ clear() {}, set() {}, dispose }) },
    env: {},
    window: {
        activeTextEditor: editorFor(doc), visibleTextEditors: [],
        createTextEditorDecorationType: () => ({ dispose }), onDidChangeVisibleTextEditors: event,
        onDidChangeTextEditorSelection: selection.event, onDidChangeActiveTextEditor: event,
        createOutputChannel: () => ({ appendLine: line => log.push(line), dispose }),
        setStatusBarMessage() {},
        showWarningMessage: async message => notices.push(message), showErrorMessage: async message => notices.push(message),
        showTextDocument: async document => (revealed = editorFor(document)),
    },
    extensions: { getExtension: () => { throw Error('The working installation must not load or call the stock extension.'); } },
    commands: {
        registerCommand: (id, run) => { commands.set(id, run); return { dispose }; },
        executeCommand: async () => {},
    },
};
const originalLoad = Module._load;
Module._load = function (id, ...args) { return id === 'vscode' ? vscode : originalLoad.call(this, id, ...args); };
const bridge = require(path.join(extensionDir, 'extension.cjs'));
const server = net.createServer(socket => {
    sockets.add(socket);
    const app = paperPort ? net.createConnection(paperPort, '127.0.0.1') : undefined;
    app?.on('error', error => notices.push(error.message));
    app?.on('data', data => socket.write(data));
    socket.once('close', () => { sockets.delete(socket); app?.destroy(); });
    let buffer = '';
    socket.setEncoding('utf8');
    socket.on('data', chunk => {
        buffer += chunk;
        for (let end; (end = buffer.indexOf('\n')) >= 0;) {
            const packet = JSON.parse(buffer.slice(0, end));
            buffer = buffer.slice(end + 1);
            packets.push({ packet, socket });
            if (app) app.write(JSON.stringify(packet) + '\n');
            else if (packet.type === 'frame' && packet.base) socket.write(JSON.stringify({ type: 'ready', session: packet.session, revision: packet.revision }) + '\n');
        }
    });
});

async function until(collect) {
    for (let i = 0; i < 300; i++) {
        const result = collect();
        if (result) return result;
        if (notices.length) throw Error(notices.join('\n') + '\n' + log.join('\n'));
        await new Promise(resolve => setTimeout(resolve, 50));
    }
    throw Error('Timed out: ' + log.join('\n'));
}

async function test() {
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    bridge.activate({ globalStorageUri: uri(path.join(globalStorage, 'paper-local.pdf-sync-gesture')), storageUri: uri(work),
        extensionUri: uri(extensionDir), asAbsolutePath: name => path.join(extensionDir, name), subscriptions: [] }, () => new Promise(resolve => {
        const socket = net.createConnection(server.address().port, '127.0.0.1', () => resolve(socket));
    }));
    const open = commands.get('paperRtex.open');
    await Promise.all([open(), open()]);
    const first = (await until(() => packets.find(({ packet }) => packet.type === 'frame' && packet.base))).packet;
    assert.equal(first.name, 'paper (Live TeX).pdf');
    assert.equal(Buffer.from(first.base, 'base64').subarray(0, 5).toString(), '%PDF-');
    assert.equal(sockets.size, 1);
    const active = vscode.window.activeTextEditor = editorFor(part);
    active.selection.active = { line: 1, character: 5 };
    selection.fire({ textEditor: active });
    const located = await until(() => packets.find(({ packet }) => packet.session === first.session && packet.type === 'caret' && packet.caret?.page === 2));
    let hit = located.packet;
    // Wait for the last layout to settle before testing reverse navigation of its caret.
    await new Promise(resolve => setTimeout(resolve, 600));
    hit = packets.filter(({ packet }) => packet.type === 'caret' && packet.session === first.session && packet.caret?.page === 2).at(-1)?.packet ?? hit;
    located.socket.write(JSON.stringify({ ...hit, type: 'jump' }) + '\n');
    await until(() => revealed?.document === part);
    assert.equal(revealed.selection.active.line, 1);
    assert.ok(Math.abs(revealed.selection.active.character - 5) <= 1);
    const index = packets.length;
    const added = '已经更新';
    const from = sourcePart.indexOf('春风');
    sourcePart = sourcePart.slice(0, from) + added + sourcePart.slice(from);
    part.version++;
    part.isDirty = true;
    changed.fire({ document: part, contentChanges: [{ rangeOffset: from, rangeLength: 0, text: added }] });
    await until(() => packets.slice(index).find(({ packet }) => packet.type === 'frame' && packet.revision > hit.revision));
    assert.ok(!fs.readFileSync(inclusion, 'utf8').includes(added));
    vscode.window.activeTextEditor = editorFor(other);
    await open();
    const second = await until(() => packets.find(({ packet }) => packet.name === 'second (Live TeX).pdf' && packet.base));
    assert.notEqual(second.packet.session, first.session);
    assert.equal(sockets.size, 2);
    commands.get('paperRtex.stop')();
    await until(() => sockets.size === 0);
    console.log('PASS: installed VSIX, real rtex, no patched extension, default MacTeX discovery, Chinese dirty buffers, two previews, and exact cross-page source navigation');
}

test().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => {
    for (const socket of sockets) socket.destroy();
    server.close();
    fs.rmSync(work, { recursive: true, force: true });
    Module._load = originalLoad;
});
