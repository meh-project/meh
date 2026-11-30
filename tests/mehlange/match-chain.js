"use strict";

const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

module.exports = async function matchChain({ folder, uri, open, send, result, diagnostics, compiler }) {
	const name = "chain/dirty.meh", file = path.join(folder, name);
	const original = fs.readFileSync(path.join(__dirname, "fixtures/match_chain.meh"), "utf8");
	fs.mkdirSync(path.dirname(file));
	open(name, original);
	await result("meh/indexStats", {});
	const diagnostic = diagnostics.get(uri(name)).diagnostics.find(d => d.code === "match-chain");
	assert.equal(diagnostic.severity, 3);
	assert.match(diagnostic.message, /matching code/);
	const getActions = () => result("textDocument/codeAction", {
		textDocument: {uri:uri(name)}, range: diagnostic.range, context: {diagnostics:[diagnostic]}
	});
	const [action] = await getActions();
	assert.equal(action.kind, "quickfix");
	const [group] = action.edit.documentChanges;
	assert.deepEqual(group.textDocument, {uri:uri(name),version:1});
	const [edit] = group.edits;
	assert.match(edit.newText, /^match code\s*\{/);
	assert.deepEqual([...edit.newText.matchAll(/\bcase (\d+):/g)].map(m => Number(m[1])), [17,2,31,0,73,9,101,4]);
	assert.match(edit.newText, /default:/);
	assert.match(edit.newText, /case 2: ret "two"/);
	assert.ok(edit.newText.includes("// The old protocol used this value for a retry."));
	const offset = ({line,character}) => original.split("\n").slice(0,line).reduce((n,s) => n+s.length+1,0)+character;
	const rewritten = original.slice(0,offset(edit.range.start))+edit.newText+original.slice(offset(edit.range.end));
	send("textDocument/didChange",{textDocument:{uri:uri(name),version:2},contentChanges:[{range:edit.range,text:edit.newText}]});
	await result("meh/indexStats", {});
	assert.equal(diagnostics.get(uri(name)).version, 2);
	assert.ok(!diagnostics.get(uri(name)).diagnostics.some(d => d.code === "match-chain" || d.severity === 1));
	assert.deepEqual(await getActions(), [], "a previous diagnostic must not produce a stale edit");
	if (compiler) {
		const binary = path.join(folder, "classify");
		const expected = "seventeen\ntwo\nthirty-one\nzero\nretry\nnine\none hundred and one\nfour\nunknown\n";
		for (const src of [original, rewritten]) {
			fs.writeFileSync(file, src);
			const build = spawnSync(compiler, ["build", file, "--static", "--stdlib", path.resolve("stdlib"), "-o", binary, "--force"], {encoding:"utf8"});
			assert.equal(build.status, 0, build.stderr);
			const run = spawnSync(binary, [], {encoding:"utf8"});
			assert.equal(run.status, 0, run.stderr); assert.equal(run.stdout, expected);
		}
	}
	send("textDocument/didClose",{textDocument:{uri:uri(name)}});
};
