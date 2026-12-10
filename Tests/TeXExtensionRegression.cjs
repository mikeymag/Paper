const assert = require('node:assert/strict');
const Module = require('node:module');
const originalLoad = Module._load;
Module._load = function (id, ...args) {
    return id === 'vscode' ? {} : originalLoad.call(this, id, ...args);
};
let bridge;
try { bridge = require('../Config/VSCodeSync/extension.cjs'); }
finally { Module._load = originalLoad; }

const settings = {
    'latex.recipes': [{ name: 'Chinese build', tools: ['xe-builder'] }],
    'latex.tools': [{ name: 'xe-builder', command: '/Library/TeX/texbin/latexmk', args: ['-pdfxe'] }],
};
const config = { get: (key, fallback) => settings[key] ?? fallback };
assert.equal(bridge.usesXeLaTeX('% !TEX program = xelatex\n\\documentclass{ctexart}', config), true);
assert.equal(bridge.usesXeLaTeX('% !LW recipe = Chinese build\n\\documentclass{ctexart}', config), true);
assert.equal(bridge.usesXeLaTeX('\\usepackage[quiet]{xeCJK}', config), true);
assert.equal(bridge.usesXeLaTeX('\\documentclass{ctexart}\n%\\usepackage{xeCJK}', config), false);
assert.equal(bridge.usesXeLaTeX('% !TEX program = lualatex\n\\documentclass{ctexart}', config), false);
assert.equal(bridge.compiledPDFPath('/workspace/notes/test.tex', '%WORKSPACE_FOLDER%/pdf/%DOCFILE%', 'article', '/workspace'),
    '/workspace/pdf/test/article.pdf');
assert.equal(bridge.compiledPDFPath('/workspace/notes/test.tex'), '/workspace/notes/test.pdf');
console.log('PASS: XeLaTeX routes to compiled PDF; CTeX remains eligible for live preview.');
