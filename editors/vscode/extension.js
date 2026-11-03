// Meh language support: check/build/run commands that surface compiler
// diagnostics, a document formatter backed by mehshape, and an outline via a
// DocumentSymbolProvider. Plain Node.js, no dependencies.
"use strict";

const vscode = require("vscode");
const { execFile } = require("child_process");
const { parse, KIND } = require("./symbols.js");
const { terminalOptions, parseDiagnostics, runWithInput } = require("./command.js");

let diagnostics;

function activate(context) {
	diagnostics = vscode.languages.createDiagnosticCollection("meh");
	context.subscriptions.push(diagnostics);

	context.subscriptions.push(
		vscode.commands.registerCommand("meh.check", () => runCompiler("check")),
		vscode.commands.registerCommand("meh.build", () => runCompiler("build")),
		vscode.commands.registerCommand("meh.run", () => runCompiler("run")),
		vscode.commands.registerCommand("meh.test", () => runCompiler("test")),
		vscode.commands.registerCommand("meh.bench", () => runCompiler("bench")),
		vscode.commands.registerCommand("meh.shape", () => shapeActive()),
		vscode.commands.registerCommand("meh.shapeWorkspace", () => shapeWorkspace())
	);

	context.subscriptions.push(
		vscode.languages.registerDocumentFormattingEditProvider("meh", {
			provideDocumentFormattingEdits(document) {
				return formatDocument(document);
			}
		}),
		vscode.languages.registerDocumentSymbolProvider("meh", {
			provideDocumentSymbols(document) {
				return documentSymbols(document);
			}
		})
	);
}

function deactivate() {}

// Maps the scanner's symbol tree onto vscode.DocumentSymbol.
function symbolKind(kind) {
	switch (kind) {
		case KIND.CLASS:
		case KIND.EXTEND:
			return vscode.SymbolKind.Class;
		case KIND.STRUCT:
		case KIND.UNION:
			return vscode.SymbolKind.Struct;
		case KIND.ENUM:
			return vscode.SymbolKind.Enum;
		case KIND.ENUM_MEMBER:
		case KIND.VARIANT_CASE:
			return vscode.SymbolKind.EnumMember;
		case KIND.CONSTANT:
			return vscode.SymbolKind.Constant;
		case KIND.VARIABLE:
			return vscode.SymbolKind.Variable;
		case KIND.VARIANT:
			return vscode.SymbolKind.Enum;
		case KIND.CAPABILITY:
			return vscode.SymbolKind.Interface;
		case KIND.INTERFACE:
			return vscode.SymbolKind.Interface;
		case KIND.FIELD:
			return vscode.SymbolKind.Field;
		case KIND.METHOD:
			return vscode.SymbolKind.Method;
		case KIND.FUNCTION:
		default:
			return vscode.SymbolKind.Function;
	}
}

function documentSymbols(document) {
	const symbols = parse(document.getText());
	function convert(symbol) {
		const range = new vscode.Range(document.positionAt(symbol.start), document.positionAt(symbol.end));
		const name = new vscode.Range(document.positionAt(symbol.nameStart), document.positionAt(symbol.nameEnd));
		const converted = new vscode.DocumentSymbol(symbol.name, symbol.detail, symbolKind(symbol.kind), range, name);
		converted.children = symbol.children.map(convert);
		return converted;
	}
	return symbols.map(convert);
}

function compilerBinary() {
	return vscode.workspace.getConfiguration("meh").get("compiler", "mehc");
}

function shapeBinary() {
	return vscode.workspace.getConfiguration("meh").get("shapeBinary", "mehshape");
}

// shapeToggleArgs returns the mehshape flags enabled by the meh.shape.*
// settings, mirroring the CLI options the GUI toggles.
function shapeToggleArgs() {
	const cfg = vscode.workspace.getConfiguration("meh");
	const args = [];
	if (cfg.get("shape.paranoid", false)) args.push("-P");
	if (cfg.get("shape.recursive", false)) args.push("-r");
	if (cfg.get("shape.formatOnly", false)) args.push("-F");
	if (cfg.get("shape.fixCaseTypos", false)) args.push("-c");
	return args;
}

function activePath() {
	const editor = vscode.window.activeTextEditor;
	if (!editor || editor.document.languageId !== "meh") {
		vscode.window.showWarningMessage("No Meh file is open.");
		return null;
	}
	return editor.document.fileName;
}

function runCompiler(command) {
	const path = activePath();
	if (!path) return;

	const bin = compilerBinary();
	const args = [command, path];
	const folder = vscode.workspace.getWorkspaceFolder(vscode.Uri.file(path));
	const cwd = folder ? folder.uri.fsPath : undefined;
	const opts = { cwd };

	// Build and run in an integrated terminal so output stays visible and
	// interactive programs work; check surfaces diagnostics in the editor.
	if (command !== "check") {
		const terminal = vscode.window.createTerminal(terminalOptions(bin, args, cwd));
		terminal.show();
		return;
	}

	vscode.window.withProgress({ location: vscode.ProgressLocation.Window, title: "mehc check" }, () => {
		return new Promise((resolve) => {
			execFile(bin, args, opts, (error, stdout, stderr) => {
				updateDiagnostics(path, (stderr || "") + (stdout || ""));
				const message = parseSummary(stdout);
				if (error) {
					vscode.window.showErrorMessage(message || "meh check failed");
				} else {
					vscode.window.showInformationMessage(message || "meh check ok");
				}
				resolve();
			});
		});
	});
}

// Parses "file:line:col: error: message" lines into VSCode diagnostics and
// sets them on the active document; the summary line from check is returned.
function updateDiagnostics(path, output) {
	const document = vscode.workspace.textDocuments.find((doc) => doc.fileName === path);
	if (!document) return;
	const uri = document.uri;
	const items = parseDiagnostics(output, path).map((item) => {
		const range = new vscode.Range(
			item.line - 1, Math.max(0, item.column - 1),
			item.line - 1, Math.max(0, item.column)
		);
		return new vscode.Diagnostic(
			range,
			item.message,
			item.severity === "warning" ? vscode.DiagnosticSeverity.Warning : vscode.DiagnosticSeverity.Error
		);
	});
	diagnostics.set(uri, items.length ? items : undefined);
}

function parseSummary(output) {
	const match = /^check: .* (ok|with \d+ warning)/m.exec(output);
	return match ? match[0] : null;
}

function formatDocument(document) {
	const bin = shapeBinary();
	return new Promise((resolve) => {
		// Format the editor's live text (not the on-disk file, which may lag
		// unsaved edits) by piping it to mehshape over stdin.
		const args = ["-p", ...shapeToggleArgs(), "-"];
		runWithInput(bin, args, document.getText()).then((result) => {
			if (result.error || result.code !== 0) {
				const detail = result.stderr.trim() || (result.error && result.error.message) || "unknown error";
				vscode.window.showErrorMessage("mehshape failed: " + detail);
				resolve([]);
				return;
			}
			const fullRange = new vscode.Range(0, 0, document.lineCount, 0);
			resolve([vscode.TextEdit.replace(fullRange, result.stdout)]);
		});
	});
}

function shapeActive() {
	const editor = vscode.window.activeTextEditor;
	if (!editor || editor.document.languageId !== "meh") {
		vscode.window.showWarningMessage("No Meh file is open.");
		return;
	}
	formatDocument(editor.document).then((edits) => {
		if (edits.length) editor.edit((edit) => edit.replace(edits[0].range, edits[0].newText));
	});
}

// shapeWorkspace runs mehshape over the first workspace folder, applying the
// same toggle settings. The recursive option (-r) is what makes a directory
// run useful, so it is forced on regardless of the setting.
function shapeWorkspace() {
	const folders = vscode.workspace.workspaceFolders;
	if (!folders || !folders.length) {
		vscode.window.showWarningMessage("No workspace is open.");
		return;
	}
	const bin = shapeBinary();
	const args = ["-r", ...shapeToggleArgs(), folders[0].uri.fsPath];
	execFile(bin, args, (error, stdout, stderr) => {
		if (error) {
			vscode.window.showErrorMessage("mehshape failed: " + (error.message || ""));
			return;
		}
		if (stdout) {
			vscode.window.showInformationMessage("mehshape: " + stdout.trim());
		} else {
			vscode.window.showInformationMessage("mehshape: no changes needed");
		}
	});
}

module.exports = { activate, deactivate };
