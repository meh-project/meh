// Small, VS Code-independent helpers shared by the extension and its tests.
"use strict";

const { spawn } = require("child_process");

function terminalOptions(binary, args, cwd) {
	return {
		name: "meh " + args[0],
		shellPath: binary,
		shellArgs: args,
		cwd
	};
}

function parseDiagnostics(output, filePath) {
	const items = [];
	for (const line of output.split("\n")) {
		const match = /^(.*):(\d+):(\d+):\s+(error|warning):\s+(.*)$/.exec(line);
		if (!match || match[1] !== filePath) continue;
		items.push({
			line: Number.parseInt(match[2], 10),
			column: Number.parseInt(match[3], 10),
			severity: match[4],
			message: match[5]
		});
	}
	return items;
}

// runWithInput invokes a program without a shell, optionally supplying stdin.
// It collects both output streams so callers can present useful failures.
function runWithInput(binary, args, input, options = {}) {
	return new Promise((resolve) => {
		let stdout = "";
		let stderr = "";
		let settled = false;
		function finish(result) {
			if (settled) return;
			settled = true;
			resolve({ stdout, stderr, ...result });
		}
		let child;
		try {
			child = spawn(binary, args, { cwd: options.cwd, shell: false });
		} catch (error) {
			finish({ error });
			return;
		}
		child.stdout.setEncoding("utf8");
		child.stderr.setEncoding("utf8");
		child.stdout.on("data", (data) => { stdout += data; });
		child.stderr.on("data", (data) => { stderr += data; });
		child.on("error", (error) => finish({ error }));
		child.on("close", (code, signal) => finish({ code, signal }));
		if (input !== undefined) child.stdin.end(input);
		else child.stdin.end();
	});
}

module.exports = { terminalOptions, parseDiagnostics, runWithInput };
