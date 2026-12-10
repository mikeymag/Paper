import { constants, accessSync } from 'node:fs';
import { createHash } from 'node:crypto';
import * as path from 'node:path';
import * as vscode from 'vscode';
import { cfg, expandHome, processEnv, resolveServer, type ServerLocation } from './upstream/src/config';
import { fontKey } from './upstream/src/fontKey';
import { ResourceLoader } from './upstream/src/resources';
import { findMainFile } from './upstream/src/root';
import { Session } from './upstream/src/session';

function executable(file: string): boolean {
  try { accessSync(file, constants.X_OK); return true; } catch { return false; }
}

function engineContext(context: vscode.ExtensionContext): vscode.ExtensionContext {
  // Realtime TeX and Paper are different extensions in the same VS Code profile.
  // Reuse the installed engine without starting or changing the other extension.
  const sibling = path.join(path.dirname(context.globalStorageUri.fsPath), 'henryxiaoyang.realtime-tex');
  return {
    globalStorageUri: vscode.Uri.file(sibling),
    globalState: { get: () => undefined },
  } as unknown as vscode.ExtensionContext;
}

function locateServer(sharedContext: vscode.ExtensionContext): ServerLocation | undefined {
  const resolved = resolveServer(sharedContext);
  if (resolved && executable(resolved.path)) return resolved;
  const override = cfg().get<string>('serverPath', '').trim();
  if (override) throw Error('The configured Realtime TeX serverPath is not executable: ' + override);
  const found = ['/opt/homebrew/bin/rtex', '/usr/local/bin/rtex'].find(executable);
  return found ? { path: found, source: 'PATH' } : undefined;
}

export async function resolveProject(document: vscode.TextDocument, readText: (file: string) => Promise<string>): Promise<string> {
  const folder = vscode.workspace.getWorkspaceFolder(document.uri);
  const configured = cfg(document.uri).get<string>('mainFile', '').trim();
  const readFile = async (file: string) => {
    try { return await readText(file); } catch { return undefined; }
  };
  const resolve = (candidates: string[]) => findMainFile({ activeFile: document.fileName, candidates, readFile,
    configured: configured ? path.resolve(folder?.uri.fsPath ?? path.dirname(document.fileName), configured) : undefined });
  const main = await resolve([]);
  if (main) return main;
  const files = folder ? await vscode.workspace.findFiles(new vscode.RelativePattern(folder, '**/*.tex'),
    '**/{node_modules,.git,build}/**', 500) : [];
  const inferred = await resolve(files.map(file => file.fsPath));
  if (!inferred) throw Error('Open the main .tex file or add a % !TEX root directive to the included file.');
  return inferred;
}

export function createSession(context: vscode.ExtensionContext, main: string, log: vscode.OutputChannel) {
  const shared = engineContext(context);
  const server = locateServer(shared);
  if (!server) return;
  const env = processEnv(shared, server, main);
  if (!env.RTEX_TEXLIVE_BIN && executable('/Library/TeX/texbin/lualatex')) {
    env.RTEX_TEXLIVE_BIN = '/Library/TeX/texbin';
  }
  if (env.RTEX_TEXLIVE_BIN) {
    const bin = expandHome(env.RTEX_TEXLIVE_BIN);
    env.PATH = [bin, env.PATH].filter(Boolean).join(path.delimiter);
  }
  env.TEXINPUTS = (env.TEXINPUTS || '.').replace(/:+$/, '') + ':' + context.asAbsolutePath('tex') + ':';

  const buildRoot = (context.storageUri ?? context.globalStorageUri).fsPath;
  const id = createHash('sha256').update(main).digest('hex');
  const diagnostics = vscode.languages.createDiagnosticCollection('paper-realtime-tex');
  const loader = new ResourceLoader(env, message => log.appendLine(message));
  const session = new Session(context, main, log, diagnostics, undefined,
    { server, env, buildDir: path.join(buildRoot, 'build', id) });
  session.glyphTextOf = (dl, id, code) => {
    const font = dl.fonts[String(id)];
    return font ? loader.textOf(font, code) : undefined;
  };
  return { session, loader, dispose() { session.dispose(); diagnostics.dispose(); } };
}

export { fontKey };
