# LaTeX in Paper

## Compiled PDF

Open the PDF produced by any LaTeX engine. Paper monitors the file and
refreshes the same tab after a complete write. No Paper VS Code extension,
rtex, or SyncTeX file is required. Unsaved Paper annotations are not overwritten.
With LaTeX Workshop, install Paper in Applications and merge these entries into
**Preferences: Open User Settings (JSON)**:

```jsonc
"latex-workshop.view.pdf.viewer": "external",
"latex-workshop.view.pdf.external.viewer.command": "/usr/bin/open",
"latex-workshop.view.pdf.external.viewer.args": ["-a", "/Applications/Paper.app", "%PDF%"]
```

Build with your usual recipe, then run **LaTeX Workshop: View LaTeX PDF file
in external viewer**. If Paper is installed elsewhere, use its actual path.
For documents that declare XeLaTeX with `% !TEX program = xelatex` or require
`xeCJK`, the Paper realtime command also opens the compiled PDF instead of
starting the LuaLaTeX engine.

## Realtime PDF and source navigation

1. Install Paper in Applications, VS Code, and TeX Live 2026 or newer
   (MacTeX is discovered automatically). Install Realtime TeX and use
   **Realtime TeX: Install rtex**, or use your own rtex on PATH. Install LaTeX
   Workshop for your normal build workflow if needed.
2. In VS Code, choose **Extensions: Install from VSIX...** and select the
   Paper Realtime TeX `.vsix`. No scripts, Node installation, changes to
   Realtime TeX, or `settings.json` editing are needed for a fresh install.
   If upgrading from a development build, remove a stale
   `paperRtex.application` override or set it to `/Applications/Paper.app`.
   If the command does not appear, run **Developer: Reload Window**.
3. Open the source in a trusted, local VS Code window and run
   **Paper: Open Realtime TeX Preview**. It opens Paper without creating
   a VS Code preview panel. LaTeX Workshop's viewer settings above are
   optional, and only affect its own compiled-PDF viewer command.
4. Move the source caret to move Paper's blinking red caret. Double-click
   the live document in Paper's reading mode to go to the source. Drag to
   select PDF text as usual. Live annotations are temporary; **Save As**
   can create a separate copy.

The Paper extension bundles a headless backend from Realtime TeX v0.0.7
(MIT; license included). It reuses the rtex executable installed by
Realtime TeX in the same VS Code profile, or the executable on PATH. The
backend is tested with rtex v0.0.11. Live-compatible edits arrive
before saving; content that needs a full pass (such as some images,
custom drawing commands and pagination) uses the next background output.
The compiled output and the realtime preview are independent tabs.

### Chinese and XeLaTeX

For live editing, use LuaLaTeX with `ctexart` or `ctex` and the CTeX,
LuaTeX-ja, and Fandol packages installed in the same TeX Live used by rtex.
On macOS Paper defaults to the portable Fandol font set for its live
process, without changing your source or normal build recipe. An explicit
`fontset` option or a project-local `ctexopts.cfg` still wins. For example,
`\documentclass[fontset=fandol]{ctexart}` also works in a normal LuaLaTeX build.
XeLaTeX output can refresh in place after every successful build, but it
does not provide the rtex caret or navigation.

### Build the VSIX (maintainers only)

Run `bash Config/VSCodeSync/package-vsix.sh /tmp/Paper-Realtime-TeX.vsix`
with `git` and `esbuild` available (`ESBUILD` can specify an executable).
The script fetches the pinned upstream source; `RTEX_UPSTREAM_SOURCE` may
point to a clean checkout of that commit for offline builds. It compiles
only the headless session and its dependencies, without the webview, and
includes the upstream MIT license in the package.
