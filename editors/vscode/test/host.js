"use strict";

const assert = require("node:assert/strict");
const path = require("node:path");
const vscode = require("vscode");

exports.run = async function () {
	const ext = vscode.extensions.getExtension("Grimdork.meh");
	assert.ok(ext);
	const root = vscode.workspace.workspaceFolders[0].uri.fsPath;
	const doc = await vscode.workspace.openTextDocument(path.join(root, "main.meh"));
	await vscode.window.showTextDocument(doc);
	await ext.activate();
	const line = doc.lineAt(1).text, start = line.indexOf("Value");
	const position = new vscode.Position(1, start + 1);
	const definition = await vscode.commands.executeCommand("vscode.executeDefinitionProvider", doc.uri, position);
	assert.ok(definition.some(location => (location.uri || location.targetUri).fsPath.endsWith("api.meh")));
	const completions = await vscode.commands.executeCommand("vscode.executeCompletionItemProvider", doc.uri, new vscode.Position(1, start), ".");
	assert.ok(completions.items.some(item => item.label === "Value"));
	const rename = await vscode.commands.executeCommand("vscode.executeDocumentRenameProvider", doc.uri, position, "Count");
	assert.equal(rename.entries().length, 2);
	const edit = new vscode.WorkspaceEdit();
	edit.insert(doc.uri, new vscode.Position(1, 2), "   ");
	await vscode.workspace.applyEdit(edit);
	await doc.save();
	assert.match(doc.getText(), /fn main\(\)\n\{/);
	const chain = await vscode.workspace.openTextDocument(path.join(root, "chain", "dirty.meh"));
	let finding;
	const until = Date.now() + 30000;
	while (!finding && Date.now() < until) {
		finding = vscode.languages.getDiagnostics(chain.uri).find(d => d.code === "match-chain" || d.code?.value === "match-chain");
		if (!finding) await new Promise(resolve => setTimeout(resolve, 100));
	}
	assert.ok(finding, "expected match-chain advisory");
	async function quickFix() {
		const actions = await vscode.commands.executeCommand("vscode.executeCodeActionProvider", chain.uri, finding.range, "quickfix");
		const action = actions.find(a => a.title === "Replace if chain with match");
		assert.ok(action?.command);
		return () => vscode.commands.executeCommand(action.command.command, ...action.command.arguments);
	}
	const stale = await quickFix();
	const furtherEdit = new vscode.WorkspaceEdit();
	furtherEdit.insert(chain.uri, chain.lineAt(chain.lineCount - 1).range.end, "\n// Another edit.\n");
	assert.ok(await vscode.workspace.applyEdit(furtherEdit));
	assert.equal(await stale(), false);
	assert.match(chain.getText(), /if   code==17/);
	const apply = await quickFix();
	assert.equal(await apply(), true);
	assert.match(chain.getText(), /match code/);
	const config = vscode.workspace.getConfiguration("meh");
	await config.update("languageServer.path", path.join(root, "absent-mehlange"), vscode.ConfigurationTarget.Workspace);
	await vscode.commands.executeCommand("meh.restartLanguageServer");
	const outline = await vscode.commands.executeCommand("vscode.executeDocumentSymbolProvider", doc.uri);
	assert.ok(outline.some(symbol => symbol.name === "main"));
	const dirty = new vscode.WorkspaceEdit();
	dirty.insert(doc.uri, new vscode.Position(1, 2), "   ");
	await vscode.workspace.applyEdit(dirty);
	const formatted = await vscode.commands.executeCommand("vscode.executeFormatDocumentProvider", doc.uri, { tabSize: 4, insertSpaces: false });
	assert.ok(formatted.length > 0);
};
