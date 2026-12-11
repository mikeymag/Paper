const { execFile } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const vscode = require('vscode');

const SP_PER_POINT = 65536 * 72.27 / 72;
const LIMIT = 64 * 1024 * 1024;
const RTEX = 'henryxiaoyang.realtime-tex';
const black = [0, 0, 0];
const pt = sp => sp / SP_PER_POINT;
const backend = () => require('./rtex-backend.cjs');

function usesXeLaTeX(source, config) {
    const header = source.split(/\r?\n/);
    const end = header.findIndex(line => !/^\s*(?:%|$)/.test(line));
    const comments = header.slice(0, end < 0 ? header.length : end).join('\n');
    const program = comments.match(/^\s*%\s*!\s*TeX\s+(?:TS-)?program\s*=\s*(\S+)/im)?.[1];
    if (program) return /^xelatex(?:-dev)?$/i.test(path.basename(program));
    const recipe = comments.match(/^\s*%\s*!\s*LW\s+recipe\s*=\s*(.+)$/im)?.[1]?.trim();
    if (recipe) {
        const names = config.get('latex.recipes', []).find(entry => entry.name === recipe)?.tools ?? [];
        return names.some(name => {
            const tool = config.get('latex.tools', []).find(entry => entry.name === name);
            return tool && (/^xelatex(?:-dev)?$/i.test(path.basename(tool.command || '')) ||
                (path.basename(tool.command || '') === 'latexmk' && tool.args?.some(arg => /^-(xelatex|pdfxe)$/.test(arg))));
        });
    }
    const preamble = source.replace(/(^|[^\\])%[^\r\n]*/g, '$1').split(/\\begin\s*\{document\}/, 1)[0];
    return /\\RequireXeTeX\b|\\(?:usepackage|RequirePackage)\s*(?:\[[^\]]*\]\s*)?\{[^}]*\bxeCJK(?:fntef)?\b/.test(preamble);
}

function compiledPDFPath(main, outDirectory, job, workspace) {
    const { dir, name } = path.parse(main);
    const substitutions = { DIR: dir, DIR_W32: dir, DOCFILE: name, DOCFILE_EXT: path.basename(main),
        DOC: path.join(dir, name), DOC_EXT: main, WORKSPACE_FOLDER: workspace ?? dir };
    const output = (outDirectory || '.').replace(/%([\w]+)%/g, (token, key) => substitutions[key] ?? token);
    return path.resolve(dir, output, path.basename((job || name) + '.pdf'));
}

async function paperApplications(setting, isDirectory = file =>
    fs.stat(file).then(stat => stat.isDirectory(), error => {
        if (error.code === 'ENOENT' || error.code === 'ENOTDIR') return false;
        throw error;
    })) {
    const requested = setting?.trim();
    const candidates = [...new Set([requested === 'Paper' ? undefined : requested,
        '/Applications/Paper.app', path.join(os.homedir(), 'Applications', 'Paper.app'), 'Paper'].filter(Boolean))];
    const available = await Promise.all(candidates.map(async app =>
        !app.includes('/') || await isDirectory(app) ? app : undefined));
    return available.filter(Boolean);
}

async function openPaper(pdf) {
    const setting = vscode.workspace.getConfiguration('paperRtex').get('application');
    const apps = await paperApplications(setting);
    let failure;
    for (const app of apps) {
        const args = pdf ? ['-a', app, '--', pdf] : ['-g', '-a', app];
        try {
            await new Promise((resolve, reject) => execFile('/usr/bin/open', args, error => error ? reject(error) : resolve()));
            return;
        } catch (error) {
            failure = error;
        }
    }
    throw Error('Install Paper.app in Applications, or set paperRtex.application to the installed app.', { cause: failure });
}

async function sourceText(file) {
    return vscode.workspace.textDocuments.find(doc => doc.fileName === file)?.getText() ?? fs.readFile(file, 'utf8');
}

async function openCompiled(main, config, fallback = false) {
    const workspace = vscode.workspace.getWorkspaceFolder(vscode.Uri.file(main))?.uri.fsPath;
    const pdf = compiledPDFPath(main, config.get('latex.outDir'), config.get('latex.jobname'), workspace);
    const exists = await fs.stat(pdf).then(stat => stat.isFile() && stat.size > 0, () => false);
    if (!exists) {
        void vscode.window.showInformationMessage(fallback
            ? 'This document needs XeLaTeX. Build it with XeLaTeX in LaTeX Workshop, then run Paper: Open Compiled TeX PDF.'
            : 'No compiled PDF found at ' + pdf + '. Build the document first, then try again.');
        return;
    }
    await openPaper(pdf);
    if (fallback) vscode.window.setStatusBarMessage('Paper: XeLaTeX PDF updates after each successful build; live cursor sync is unavailable.', 6000);
}

function ink(lists, resources) {
    const { fontKey } = backend();
    const glyphs = [], rules = [], colors = new Map();
    let color = black;
    for (const { dl, items, dx = 0, dy = 0 } of lists) {
        for (const [tag, ...args] of items) {
            if (tag === 'c') {
                const [stack, op, value] = args;
                const saved = colors.get(stack) ?? [];
                colors.set(stack, saved);
                if (op === 2 || op === 'pop') color = saved.pop() ?? black;
                else {
                    if (op === 1 || op === 'push') saved.push(color);
                    const parts = String(value || '').trim().split(/\s+/);
                    const values = parts.slice(0, -1).map(Number);
                    const operator = parts.at(-1);
                    const rgb = operator === 'rg' ? values
                        : operator === 'g' ? Array(3).fill(values[0])
                        : operator === 'k' && values.length === 4 ? values.slice(0, 3).map(v => (1 - v) * (1 - values[3])) : undefined;
                    if (rgb?.length === 3 && rgb.every(n => Number.isFinite(n) && n >= 0 && n <= 1)) color = rgb;
                    else return;
                }
            } else if (tag === 'g') {
                const [id, code, index, x, y, width, adjustment] = args;
                const desc = dl.fonts[String(id)];
                const font = desc && resources.get(fontKey(desc));
                if (!font || font.resource.kind === 'missing') return;
                const r = font.resource;
                const text = r.text?.[code] ??
                    (Number.isInteger(code) && code >= 32 && code <= 0x10ffff ? String.fromCodePoint(code) : '');
                if (r.kind === 'sfnt' && !(index > 0) ||
                    r.kind === 'type1' && !r.glyphs[code] && text.trim()) return;
                glyphs.push({ font: font.id, code, index: index ?? undefined, text, color,
                    x: pt(x + dx), y: pt(y + dy), width: pt(width), size: pt(desc.size ?? 655360),
                    stretch: (1 + (adjustment ?? 0) / 1e6) * ((desc.extend || 1000) / 1000) * (r.extend || 1),
                    shear: (desc.slant ?? 0) / 1000 || r.slant || 0 });
            } else if (tag === 'r') {
                const [x, y, width, height] = args;
                rules.push({ x: pt(x + dx), y: pt(y + dy), width: pt(width), height: pt(height), color });
            } else if (tag !== 'm') {
                // Keep the compiled PDF rather than dropping an image, transform or drawing.
                return;
            }
        }
    }
    return { glyphs, rules };
}

function capture(session) {
    const { model, layoutPdfPath, layoutVersion } = session;
    const pages = [];
    const lists = new Set();
    for (const [page, base] of model.pages) {
        const hidden = model.hiddenLines(page);
        const overlays = model.overlaysOn(page);
        if (!hidden.size && !overlays.length) continue;
        const rows = base.dl.lines;
        const erase = mergeRows([...hidden].map(i => rows[i]).filter(Boolean).map(row => [
            pt(row.x) - 0.6, pt(row.y - row.h) - 1, pt(row.w) + 1.2, pt(row.h + row.d) + 2
        ]));
        const whole = base.exact ? [{ dl: base.dl, items: base.dl.other ?? [] },
            ...rows.flatMap((row, i) => hidden.has(i) ? [] : [{ dl: base.dl, items: row.items }])] : null;
        const overlay = overlays.map(({ overlay, rows }) => rows.map(({ line, dx, dy }) =>
            ({ dl: overlay.dl, items: line.items, dx, dy })));
        if (whole) lists.add(base.dl);
        for (const group of overlay) for (const row of group) lists.add(row.dl);
        pages.push({ page, erase, whole, overlay });
    }
    return { layoutPdfPath, layoutVersion, pages, lists: [...lists] };
}

function mergeRows(rects) {
    // Overlapping holes would become visible again with an even-odd PDF clip.
    const result = [];
    for (const next of rects) {
        let [x, y, w, h] = next;
        for (let i = result.length - 1; i >= 0; i--) {
            const [a, b, c, d] = result[i];
            if (x < a + c && a < x + w && y < b + d && b < y + h) {
                const right = Math.max(x + w, a + c), bottom = Math.max(y + h, b + d);
                x = Math.min(x, a); y = Math.min(y, b);
                w = right - x; h = bottom - y;
                result.splice(i, 1);
                i = result.length;
            }
        }
        result.push([x, y, w, h]);
    }
    return result;
}

class Preview {
    constructor(session, loader, socket, onClose, log) {
        this.session = session;
        this.loader = loader;
        this.log = log;
        this.id = randomUUID();
        this.epoch = 0;
        this.visible = -1;
        this.resources = new Map();
        this.socket = socket;
        this.socket.setEncoding('utf8');
        this.socket.on('error', error => log.appendLine(String(error)));
        this.socket.on('close', () => { this.dispose(); onClose(); });
        let received = '';
        this.socket.on('data', chunk => {
            received += chunk;
            if (received.length > 8192) { this.socket.destroy(); return; }
            for (let i; (i = received.indexOf('\n')) >= 0;) {
                try {
                    const message = JSON.parse(received.slice(0, i));
                    if (message.session?.toLowerCase() === this.id) {
                        if (message.type === 'ready') {
                            this.ready = true;
                            clearTimeout(this.startTimer);
                            vscode.window.setStatusBarMessage('Live TeX opened in Paper', 3500);
                            log.appendLine(`[shown] ${this.session.sourceFile}`);
                        } else if (message.type === 'jump' && message.revision === this.visible && this.epoch === this.visible) {
                            void this.jump(message.caret, message.revision).catch(error => log.appendLine(String(error)));
                        }
                    }
                } catch (error) { log.appendLine(String(error)); }
                received = received.slice(i + 1);
            }
        });
        this.startTimer = setTimeout(() => {
            if (!this.ready && !this.closed) void vscode.window.showWarningMessage(
                'Paper has not received the first live preview yet. Check Realtime TeX for build or setup errors.');
        }, 12000);
        this.events = [
            session.onOutput(event => {
                if (event.kind === 'reset') this.layout = undefined;
                if (['layout', 'paragraph', 'dropOverlays', 'reset'].includes(event.kind)) this.schedule();
            }),
            session.onScreen?.(screen => {
                if (!['error', 'notInstalled'].includes(screen.screen)) return;
                if (this.startError === screen.message) return;
                this.startError = screen.message;
                clearTimeout(this.startTimer);
                log.appendLine(screen.message);
                void vscode.window.showWarningMessage(screen.message + ' See the Realtime TeX output for details.');
            }),
            vscode.window.onDidChangeTextEditorSelection(e => this.scheduleCaret(e.textEditor)),
            vscode.window.onDidChangeActiveTextEditor(e => this.scheduleCaret(e))
        ].filter(Boolean);
        this.schedule();
    }
    send(type, fields) {
        if (this.closed || this.socket.destroyed) return false;
        const packet = JSON.stringify({ type, session: this.id, ...fields }) + '\n';
        if (Buffer.byteLength(packet) > LIMIT - 1) return false;
        this.socket.write(packet);
        return true;
    }
    schedule() {
        this.epoch++;
        clearTimeout(this.timer);
        this.timer = setTimeout(() => void this.frame().catch(error => this.log.appendLine(String(error))), 35);
    }
    async frame() {
        if (this.closed || this.writing || !this.session.model.hasLayout) return;
        if (this.socket.writableNeedDrain) {
            if (!this.waitingForDrain) {
                this.waitingForDrain = true;
                this.socket.once('drain', () => { this.waitingForDrain = false; this.schedule(); });
            }
            return;
        }
        this.writing = true;
        const revision = this.epoch;
        try {
            const snapshot = capture(this.session);
            let base;
            if (this.layout !== snapshot.layoutVersion) {
                const info = await fs.stat(snapshot.layoutPdfPath);
                if (info.size > 44_000_000) {
                    this.warnOnce('This PDF is too large for Live TeX. Open the compiled PDF in Paper instead.');
                    return;
                }
                base = (await fs.readFile(snapshot.layoutPdfPath)).toString('base64');
            }
            const loaded = await this.loader.fontsFor(snapshot.lists, new Set(this.resources.keys()));
            if (revision !== this.epoch || this.closed) return;
            const fonts = [];
            for (const [key, resource] of loaded) {
                const id = this.resources.size;
                this.resources.set(key, { id, resource });
                if (resource.kind === 'sfnt') fonts.push({ id, kind: resource.kind, data: Buffer.from(resource.data).toString('base64') });
                if (resource.kind === 'type1') fonts.push({ id, kind: resource.kind, upem: resource.upem, glyphs: resource.glyphs });
            }
            const waitingPages = [];
            const patches = snapshot.pages.flatMap(p => {
                const overlays = p.overlay.map(group => ink(group, this.resources));
                if (overlays.some(o => !o)) { waitingPages.push(p.page); return []; }
                return [{ page: p.page, erase: p.erase, whole: p.whole ? ink(p.whole, this.resources) : undefined,
                    overlay: { glyphs: overlays.flatMap(o => o.glyphs), rules: overlays.flatMap(o => o.rules) } }];
            });
            const name = path.basename(this.session.sourceFile, path.extname(this.session.sourceFile)) + ' (Live TeX).pdf';
            if (!this.send('frame', { name, revision, layout: snapshot.layoutVersion, base, patches, fonts, waitingPages })) {
                for (const key of loaded.keys()) this.resources.delete(key);
                if (!this.closed) this.warnOnce('The live update exceeds the preview size limit. Open the compiled PDF in Paper instead.');
                return;
            }
            this.layout = snapshot.layoutVersion;
            this.waitingPages = waitingPages;
            this.visible = revision;
            this.scheduleCaret(vscode.window.activeTextEditor);
        } finally {
            this.writing = false;
            if (revision !== this.epoch && !this.closed) {
                clearTimeout(this.timer);
                this.timer = setTimeout(() => void this.frame().catch(error => this.log.appendLine(String(error))), 15);
            }
        }
    }
    warnOnce(message) {
        if (this.lastWarning === message) return;
        this.lastWarning = message;
        clearTimeout(this.startTimer);
        this.log.appendLine(message);
        void vscode.window.showWarningMessage(message);
    }
    scheduleCaret(editor) {
        clearTimeout(this.caretTimer);
        const token = this.caretToken = (this.caretToken ?? 0) + 1;
        if (!editor || !this.session.relPath(editor.document) || editor.selections.length !== 1) return;
        this.caretTimer = setTimeout(() => void this.caret(editor, token).catch(error => this.log.appendLine(String(error))), 35);
    }
    async caret(editor, token) {
        const revision = this.visible;
        if (revision < 0 || revision !== this.epoch) return;
        const offset = editor.document.offsetAt(editor.selection.active);
        const match = await this.session.previewTargetAt(editor.document, offset);
        if (token !== this.caretToken || revision !== this.epoch) return;
        this.send('caret', { revision, caret: match && !this.waitingPages?.includes(match.page) ? { page: match.page, x: pt(match.x), y: pt(match.y),
            size: match.size ? pt(match.size) : undefined } : undefined });
    }
    async jump(point, revision) {
        if (!Number.isInteger(point?.page) || !Number.isFinite(point.x) || !Number.isFinite(point.y)) return;
        const request = this.jumpRequest = (this.jumpRequest ?? 0) + 1;
        const result = await this.session.sourceAt(point.page, point.x * SP_PER_POINT, point.y * SP_PER_POINT);
        if (!result || this.closed || this.epoch !== revision || request !== this.jumpRequest) return;
        const { doc, offset } = result;
        const existing = vscode.window.visibleTextEditors.find(e => e.document.uri.toString() === doc.uri.toString());
        const editor = await vscode.window.showTextDocument(doc, { viewColumn: existing?.viewColumn ?? vscode.ViewColumn.One, preserveFocus: false });
        const p = doc.positionAt(offset);
        editor.selection = new vscode.Selection(p, p);
        editor.revealRange(new vscode.Range(p, p), vscode.TextEditorRevealType.InCenterIfOutsideViewport);
        // Raise the exact editor window after positioning it through its extension host.
        await vscode.commands.executeCommand('workbench.action.focusActiveEditorGroup');
        await vscode.commands.executeCommand('workbench.action.focusWindow');
    }
    dispose() {
        if (this.closed) return;
        this.closed = true;
        this.socket.destroy();
        clearTimeout(this.timer);
        clearTimeout(this.caretTimer);
        clearTimeout(this.startTimer);
        for (const sub of this.events ?? []) sub.dispose();
    }
}

async function connectPaper() {
    await openPaper();
    let last;
    for (let i = 0; i < 35; i++) {
        try {
            return await new Promise((resolve, reject) => {
                const socket = net.createConnection({ host: '127.0.0.1', port: 47822 });
                socket.once('error', reject);
                socket.setTimeout(200, () => socket.destroy(Error('Paper connection timed out')));
                socket.once('connect', () => { socket.setTimeout(0); resolve(socket); });
            });
        } catch (error) {
            last = error;
            await new Promise(resolve => setTimeout(resolve, 100));
        }
    }
    throw Error('Could not connect to Paper. Check that the current version of Paper is running. ' + last?.message);
}

function activate(context, connect = connectPaper) {
    const previews = new Map();
    const starting = new Set();
    let generation = 0;
    const log = vscode.window.createOutputChannel('Paper Realtime TeX');
    const activeSource = () => {
        const editor = vscode.window.activeTextEditor;
        if (!editor || editor.document.uri.scheme !== 'file' || !/\.tex$/i.test(editor.document.fileName)) {
            throw Error('Open a local .tex file first.');
        }
        return editor;
    };
    const runCompiled = async () => {
        try {
            const editor = activeSource();
            const main = await backend().resolveProject(editor.document, sourceText);
            await openCompiled(main, vscode.workspace.getConfiguration('latex-workshop', vscode.Uri.file(main)));
        } catch (error) { void vscode.window.showErrorMessage('Could not open the compiled PDF in Paper: ' + error.message); }
    };
    const stop = () => {
        generation++;
        const active = [...previews.values()];
        previews.clear();
        for (const { preview } of active) preview.dispose();
    };
    const forDocument = (doc, update) => {
        for (const [main, { session }] of previews) {
            if (main === doc.fileName || !previews.has(doc.fileName)) update(session);
        }
    };
    context.subscriptions.push(log, { dispose: stop },
        vscode.workspace.onDidChangeTextDocument(event => forDocument(event.document, session => session.onDidChangeDocument(event))),
        vscode.workspace.onDidOpenTextDocument(doc => forDocument(doc, session => session.onDidOpenDocument(doc))),
        vscode.workspace.onDidCloseTextDocument(doc => forDocument(doc, session => {
            void session.onDidCloseDocument(doc).catch(error => log.appendLine(String(error)));
        })));
    context.subscriptions.push(vscode.commands.registerCommand('paperRtex.compiled', runCompiled));
    context.subscriptions.push(vscode.commands.registerCommand('paperRtex.open', async () => {
        if (process.platform !== 'darwin' || vscode.env.remoteName) {
            return void vscode.window.showWarningMessage('Paper live preview needs a local macOS VS Code window.');
        }
        if (!vscode.workspace.isTrusted) {
            const open = 'Manage Workspace Trust';
            const choice = await vscode.window.showWarningMessage('Trust this LaTeX project before starting its realtime build.', open);
            if (choice === open) await vscode.commands.executeCommand('workbench.trust.manage');
            return;
        }
        let main;
        let acquired = false;
        try {
            const editor = activeSource();
            main = await backend().resolveProject(editor.document, sourceText);
            const config = vscode.workspace.getConfiguration('latex-workshop', vscode.Uri.file(main));
            if (usesXeLaTeX(await sourceText(main), config)) {
                await openCompiled(main, config, true);
                return;
            }
            const existing = previews.get(main);
            if (existing) {
                if (existing.preview.ready) existing.preview.send('show', { revision: existing.preview.visible });
                if (!existing.session.running) await existing.session.start();
                return;
            }
            if (starting.has(main)) return;
            if (previews.size + starting.size >= 6) throw Error('Close a Live TeX tab in Paper before starting another preview.');
            starting.add(main);
            acquired = true;
            const activation = generation;
            const handle = backend().createSession(context, main, log);
            if (!handle) {
                const install = 'Install rtex in Realtime TeX';
                const canInstall = vscode.extensions.getExtension(RTEX) ? [install] : [];
                const choice = await vscode.window.showWarningMessage(
                    'Install rtex with Realtime TeX or put rtex on PATH, then run the Paper preview command again.', ...canInstall);
                if (choice === install) await vscode.commands.executeCommand('realtimeTex.installRtex');
                return;
            }
            let live;
            try {
                const socket = await connect();
                if (activation !== generation) { socket.destroy(); handle.dispose(); return; }
                live = new Preview(handle.session, handle.loader, socket, () => {
                    if (previews.get(main)?.preview === live) previews.delete(main);
                    handle.dispose();
                }, log);
                previews.set(main, { ...handle, preview: live });
                await handle.session.start();
            } catch (error) {
                if (live) live.dispose();
                else handle.dispose();
                throw error;
            }
            vscode.window.setStatusBarMessage('Waiting for the first Live TeX page in Paper…', 3500);
        } catch (error) {
            log.appendLine(String(error));
            void vscode.window.showErrorMessage('Could not start Paper live preview: ' + error.message);
        } finally { if (acquired) starting.delete(main); }
    }));
    context.subscriptions.push(vscode.commands.registerCommand('paperRtex.stop', stop));
}

module.exports = { activate, capture, ink, SP_PER_POINT, usesXeLaTeX, compiledPDFPath, paperApplications };
