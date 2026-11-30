"use strict";

const fs = require("fs");
const path = require("path");
const vscode = require("vscode");
const { LanguageClient, State, CloseAction, ErrorAction, TransportKind } = require("vscode-languageclient/node");

function executable(command) {
	const candidates = command.includes("/") || command.includes("\\") ? [path.resolve(command)]
		: (process.env.PATH || "").split(path.delimiter).filter(Boolean).map(dir => path.join(dir, command));
	for (let candidate of candidates) {
		if (process.platform === "win32" && !path.extname(candidate)) candidate += ".exe";
		try {
			fs.accessSync(candidate, fs.constants.X_OK);
			if (fs.statSync(candidate).isFile()) return candidate;
		} catch {}
	}
}

function serverPath(config) {
	const override = config.get("languageServer.path");
	if (override) return executable(override) || override;
	const compiler = executable(config.get("compiler", "mehc"));
	const name = process.platform === "win32" ? "mehlange.exe" : "mehlange";
	const sibling = compiler && path.join(path.dirname(compiler), name);
	return (sibling && executable(sibling)) || executable(name) || sibling || name;
}

function currentVersions(changes) {
	for (const { textDocument } of changes || []) {
		if (!textDocument) continue;
		const doc = vscode.workspace.textDocuments.find(d => d.uri.toString() === vscode.Uri.parse(textDocument.uri).toString());
		if (textDocument.version === null ? doc && doc.isDirty : !doc || doc.version !== textDocument.version) return false;
	}
	return true;
}

class ServerConnection {
	constructor(onConnection) {
		this.onConnection = onConnection;
		this.watcher = vscode.workspace.createFileSystemWatcher("**/{*.meh,meh.mod,meh.lock}");
	}
	get connected() { return this.client && this.client.isRunning(); }

	start() {
		if (this.starting) return this.starting;
		this.starting = this.launch().finally(() => { this.starting = undefined; });
		return this.starting;
	}

	async launch() {
		if (this.connected || this.disposed) return;
		const config = vscode.workspace.getConfiguration("meh");
		const command = serverPath(config);
		const client = new LanguageClient("meh", "Meh", { command, transport: TransportKind.stdio }, {
			documentSelector: [{ language: "meh", scheme: "file" }, { language: "meh", scheme: "untitled" }],
			initializationOptions: { shape: config.get("shape"), target: config.get("target") },
			middleware: {
				async provideCodeActions(document, range, context, token, next) {
					const version = document.version;
					const actions = await next(document, range, context, token);
					if (document.version !== version || token.isCancellationRequested) return [];
					// The 8.x client drops TextDocumentEdit versions when converting
					// code actions. Keep the source version until the user applies it.
					for (const action of actions || []) {
						if (!action.edit || action.command) continue;
						action.command = {title: action.title, command: "meh.applyShapeQuickFix",
							arguments: [document.uri.toString(), version, action.edit]};
						action.edit = undefined;
					}
					return actions;
				},
				async provideRenameEdits(document, position, newName, token) {
					const params = { textDocument: { uri: document.uri.toString() }, position, newName };
					const change = await client.sendRequest("textDocument/rename", params, token);
					if (!change || token.isCancellationRequested) return;
					const edit = await client.protocol2CodeConverter.asWorkspaceEdit(change, token);
					if (!currentVersions(change.documentChanges)) throw new Error("Sources changed during rename. Run Rename again.");
					return edit;
				},
				async provideDocumentFormattingEdits(document, options, token, next) {
					const version = document.version;
					const edits = await next(document, options, token);
					return version === document.version && !token.isCancellationRequested ? edits : [];
				}
			},
			synchronize: { configurationSection: "meh", fileEvents: this.watcher },
			errorHandler: {
				error: () => ({ action: ErrorAction.Shutdown }),
				closed: () => ({ action: CloseAction.DoNotRestart })
			},
			initializationFailedHandler: () => false
		});
		this.client = client;
		const unavailable = () => {
			if (this.client !== client || this.disposed) return;
			this.client = undefined;
			this.onConnection(false);
			void vscode.window.showWarningMessage("Meh language server unavailable at " + command, "Restart")
				.then(action => { if (action === "Restart") return this.start(); });
		};
		client.onDidChangeState(({ oldState, newState }) => {
			if (newState === State.Running) this.onConnection(true);
			if (oldState === State.Running && newState === State.Stopped) unavailable();
		});
		try { await client.start(); }
		catch { unavailable(); }
	}

	async stop() {
		this.disposed = true;
		if (this.starting) await this.starting;
		if (this.connected) await this.client.stop();
		this.watcher.dispose();
	}
}

module.exports = { ServerConnection, currentVersions };
