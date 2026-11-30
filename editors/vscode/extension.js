"use strict";

const vscode = require("vscode");
const { execFile } = require("child_process");
const { parse, KIND } = require("./symbols.js");
const { terminalOptions, parseDiagnostics, runWithInput } = require("./command.js");

const { ServerConnection, currentVersions } = require("./server.js");

let diagnostics;
let connection;

function activate(context) {
	diagnostics = vscode.languages.createDiagnosticCollection("meh");
	context.subscriptions.push(diagnostics);

	context.subscriptions.push(
		vscode.commands.registerCommand("meh.restartLanguageServer", async () => {
			await connection.stop();
			connection = new ServerConnection(setConnected);
			await connection.start();
		}),
		vscode.commands.registerCommand("meh.applyShapeQuickFix", (uri, version, edit) => {
			const doc = vscode.workspace.textDocuments.find(d => d.uri.toString() === uri);
			if (!doc || doc.version !== version) {
				void vscode.window.showInformationMessage("The Meh source changed. Request the quick fix again.");
				return false;
			}
			return vscode.workspace.applyEdit(edit);
		}),
		vscode.commands.registerCommand("meh.check", () => runCompiler("check")),
		vscode.commands.registerCommand("meh.build", () => runCompiler("build")),
		vscode.commands.registerCommand("meh.run", () => runCompiler("run")),
		vscode.commands.registerCommand("meh.test", () => runCompiler("test")),
		vscode.commands.registerCommand("meh.bench", () => runCompiler("bench")),
		vscode.commands.registerCommand("meh.shape", () => shapeActive()),
		vscode.commands.registerCommand("meh.shapeWorkspace", () => shapeWorkspace())
	);

	let fallback;
	function setConnected(active) {
		if (fallback) fallback.dispose();
		fallback = undefined;
		if (active) { diagnostics.clear(); return; }
		fallback = vscode.Disposable.from(
			vscode.languages.registerDocumentFormattingEditProvider("meh", { provideDocumentFormattingEdits: formatDocument }),
			vscode.languages.registerDocumentSymbolProvider("meh", { provideDocumentSymbols: documentSymbols })
		);
	}
	setConnected(false);
	context.subscriptions.push({ dispose() { if (fallback) fallback.dispose(); } });
	connection = new ServerConnection(setConnected);
	return connection.start();
}

function deactivate() { return connection && connection.stop(); }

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

// shapeToggleArgs returns the mehc shape flags enabled by the meh.shape.*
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
				if (!connection.connected) updateDiagnostics(path, (stderr || "") + (stdout || ""));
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
	const bin = compilerBinary();
	return new Promise((resolve) => {
		// Format the editor's live text (not the on-disk file, which may lag
		// unsaved edits) by piping it to mehc shape over stdin.
		const args = ["shape", "-p", ...shapeToggleArgs(), "-"];
		runWithInput(bin, args, document.getText()).then((result) => {
			if (result.error || result.code !== 0) {
				const detail = result.stderr.trim() || (result.error && result.error.message) || "unknown error";
				vscode.window.showErrorMessage("mehc shape failed: " + detail);
				resolve([]);
				return;
			}
			const fullRange = new vscode.Range(0, 0, document.lineCount, 0);
			resolve([vscode.TextEdit.replace(fullRange, result.stdout)]);
		});
	});
}

async function shapeActive() {
	const editor = vscode.window.activeTextEditor;
	if (!editor || editor.document.languageId !== "meh") {
		vscode.window.showWarningMessage("No Meh file is open.");
		return;
	}
	if (connection.connected) return vscode.commands.executeCommand("editor.action.formatDocument");
	const version = editor.document.version;
	const edits = await formatDocument(editor.document);
	if (edits.length && editor.document.version === version) await editor.edit(edit => edit.replace(edits[0].range, edits[0].newText));
}

async function shapeWorkspace() {
	const folders = vscode.workspace.workspaceFolders;
	if (!folders || !folders.length) {
		vscode.window.showWarningMessage("No workspace is open.");
		return;
	}
	if (connection.connected) {
		const client = connection.client;
		const change = await client.sendRequest("meh/formatWorkspace", {});
		if (!change.documentChanges.length) return vscode.window.showInformationMessage("Meh sources are already formatted.");
		const edit = new vscode.WorkspaceEdit();
		for (const group of change.documentChanges) {
			const uri = vscode.Uri.parse(group.textDocument.uri);
			const doc = await vscode.workspace.openTextDocument(uri);
			if (group.textDocument.version !== null && doc.version !== group.textDocument.version ||
				group.textDocument.version === null && doc.isDirty) {
				return vscode.window.showWarningMessage("Sources changed during formatting. Run Format Workspace again.");
			}
			for (const item of group.edits) {
				edit.replace(uri, client.protocol2CodeConverter.asRange(item.range), item.newText,
					{ label: "Format " + vscode.workspace.asRelativePath(uri), needsConfirmation: true });
			}
		}
		if (!currentVersions(change.documentChanges)) return vscode.window.showWarningMessage("Sources changed during formatting. Run Format Workspace again.");
		return vscode.workspace.applyEdit(edit);
	}
	const edit = new vscode.WorkspaceEdit();
	const versions = new Map();
	for (const uri of await vscode.workspace.findFiles("**/*.meh")) {
		const document = await vscode.workspace.openTextDocument(uri);
		versions.set(document, document.version);
		const edits = await formatDocument(document);
		for (const item of edits) {
			if (document.getText(item.range) !== item.newText) edit.replace(uri, item.range, item.newText,
				{ label: "Format " + vscode.workspace.asRelativePath(uri), needsConfirmation: true });
		}
	}
	if ([...versions].some(([doc, version]) => doc.version !== version)) {
		return vscode.window.showWarningMessage("Sources changed during formatting. Run Format Workspace again.");
	}
	if (edit.size) return vscode.workspace.applyEdit(edit);
	return vscode.window.showInformationMessage("Meh sources are already formatted.");
}

module.exports = { activate, deactivate };
