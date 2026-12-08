"use strict";

const { spawn, spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const assert = require("node:assert/strict");

const folder = fs.mkdtempSync(path.join(process.env.TMPDIR || "/tmp/meh-build", "mehlange-"));
const uri = name => pathToFileURL(path.join(folder, name)).href;
const measured = process.argv.includes("--benchmark") && process.platform === "darwin";
const child = spawn(measured ? "/usr/bin/time" : process.argv[2], measured ? ["-l", process.argv[2]] : [], { stdio: ["pipe", "pipe", "inherit"] });
let buffer = Buffer.alloc(0), next = 0, finished = false;
const protocolErrors = [];
const requests = new Map(), diagnostics = new Map();
const timeout = setTimeout(() => { child.stdin.end(); child.kill(); throw Error("Server timed out at request " + next); }, process.argv.includes("--benchmark") ? 600000 : 120000);
child.on("exit", (code, signal) => {
	if (!finished || code !== 0) throw Error("Unexpected server exit " + (signal || code) + " at request " + next);
});
child.stdout.on("data", data => {
	buffer = Buffer.concat([buffer, data]);
	while (buffer.length) {
		const end = buffer.indexOf("\r\n\r\n");
		if (end < 0) break;
		const size = Number(/^Content-Length: (\d+)$/im.exec(buffer.subarray(0, end).toString())[1]);
		if (buffer.length < end + 4 + size) break;
		const msg = JSON.parse(buffer.subarray(end + 4, end + 4 + size));
		buffer = buffer.subarray(end + 4 + size);
		if (msg.method === "textDocument/publishDiagnostics") diagnostics.set(msg.params.uri, msg.params);
		else if (msg.error && msg.id === null) protocolErrors.push(msg.error.code);
		else if (requests.has(msg.id)) { requests.get(msg.id)(msg); requests.delete(msg.id); }
	}
});
function frame(method, params, id) {
	const body = JSON.stringify({ jsonrpc: "2.0", id, method, params });
	return "Content-Length: " + Buffer.byteLength(body) + "\r\n\r\n" + body;
}
function send(method, params, id) {
	child.stdin.write(frame(method, params, id));
}
function request(method, params) {
	const id = ++next;
	return new Promise(resolve => { requests.set(id, resolve); send(method, params, id); });
}
async function result(method, params) {
	const msg = await request(method, params);
	assert.equal(msg.error, undefined, JSON.stringify(msg.error)); return msg.result;
}
function open(name, text) {
	send("textDocument/didOpen", { textDocument: { uri: uri(name), languageId: "meh", version: 1, text } });
}
const at = (name, line, character) => ({ textDocument: { uri: uri(name) }, position: { line, character } });
async function main() {
	const lib = "@mod lib\r\n// Reads a value.\r\nfn Get(x:int64) int64 { ret x }\r\n";
	const caller = '@inc ./lib\nfn main() { println("😀{}", lib.Get(1)) }\nfn shadow(Get:int64) int64 { ret Get }\n';
	fs.mkdirSync(path.join(folder, "lib"));
	fs.writeFileSync(path.join(folder, "lib/api.meh"), lib);
	fs.writeFileSync(path.join(folder, "main.meh"), caller);
	const initialize = ++next;
	const initialized = frame("initialized", {});
	const response = await new Promise(resolve => {
		requests.set(initialize, resolve);
		child.stdin.write(frame("initialize", { rootUri: uri(""), initializationOptions: { stdlib: path.resolve("stdlib") } }, initialize) + initialized.slice(0, 9));
	});
	assert.equal(response.result.capabilities.positionEncoding, "utf-16");
	child.stdin.write(initialized.slice(9));
	open("lib/api.meh", lib);
	const sym = at("lib/api.meh", 2, 4);
	assert.match((await result("textDocument/hover", sym)).contents.value, /Get\(x:int64\) int64/);
	const renamed = await result("textDocument/rename", { ...sym, newName: "Read" });
	const edits = renamed.documentChanges.sort((a,b) => a.textDocument.uri.localeCompare(b.textDocument.uri));
	assert.equal(edits.length, 2);
	assert.deepEqual(edits.map(e => e.textDocument.version), [1, null]);
	assert.deepEqual(edits.map(e => e.edits.map(edit => [edit.range.start.character, edit.newText])), [[[3, "Read"]], [[caller.split("\n")[1].indexOf("Get"), "Read"]]]);
	const [definitionEdit, useEdit] = edits.map(group => group.edits[0]);
	const applyUse = caller.split("\n");
	const {start, end} = useEdit.range;
	assert.equal(start.line, end.line);
	applyUse[start.line] = applyUse[start.line].slice(0, start.character) + useEdit.newText + applyUse[start.line].slice(end.character);
	const newCaller = applyUse.join("\n");
	assert.ok(newCaller.includes("fn shadow(Get:int64) int64 { ret Get }"));
	fs.writeFileSync(path.join(folder, "main.meh"), newCaller);
	send("workspace/didChangeWatchedFiles", {changes:[{uri:uri("main.meh"),type:2}]});
	send("textDocument/didChange", {textDocument:{uri:uri("lib/api.meh"),version:2},contentChanges:[{range:definitionEdit.range,text:definitionEdit.newText}]});
	const renamedUse = at("main.meh", start.line, start.character + 1);
	assert.match((await result("textDocument/hover", renamedUse)).contents.value, /Read\(x:int64\)/);
	assert.equal((await result("textDocument/definition", renamedUse)).uri, uri("lib/api.meh"));
	const occurrences = await result("textDocument/references", {...renamedUse,context:{includeDeclaration:true}});
	assert.deepEqual(occurrences.map(item => item.uri).sort(), [uri("lib/api.meh"),uri("main.meh")]);
	fs.writeFileSync(path.join(folder, "main.meh"), caller);
	send("workspace/didChangeWatchedFiles", {changes:[{uri:uri("main.meh"),type:2}]});
	send("textDocument/didChange", {textDocument:{uri:uri("lib/api.meh"),version:3},contentChanges:[{text:lib}]});
	open("main.meh", caller);
	const call = at("main.meh", 1, caller.split("\n")[1].indexOf("Get") + 1);
	assert.equal((await result("textDocument/definition", call)).uri, uri("lib/api.meh"));
	const stats = await result("meh/indexStats", {});
	await result("textDocument/hover", call);
	assert.deepEqual(await result("meh/indexStats", {}), stats);
	send("textDocument/didChange", { textDocument: {uri: uri("lib/api.meh"), version: 4}, contentChanges: [{text: lib.replaceAll("int64", "string")}] });
	assert.match((await result("textDocument/hover", call)).contents.value, /x:string/);
	assert.ok(diagnostics.get(uri("main.meh")).diagnostics.some(d => d.severity === 1));
	send("textDocument/didClose", { textDocument: { uri: uri("lib/api.meh") } });
	await result("textDocument/hover", call);
	assert.ok(!diagnostics.get(uri("main.meh")).diagnostics.some(d => d.severity === 1));
	// Ensure positions after a supplementary character address the right bytes.
	const first = caller.split("\n")[1].indexOf("Get");
	send("textDocument/didChange", { textDocument: {uri: uri("main.meh"), version: 2}, contentChanges: [{range: {start:{line:1,character:first}, end:{line:1,character:first+3}}, text:"Nope"}] });
	await result("meh/indexStats", {});
	assert.ok(diagnostics.get(uri("main.meh")).diagnostics.some(d => d.severity === 1));
	function change(name, version, text) {
		send("textDocument/didChange", { textDocument: {uri: uri(name), version}, contentChanges:[{text}] });
	}
	change("main.meh", 3, '@inc ./lib\nfn main() { lib. }\n');
	const completions = await result("textDocument/completion", at("main.meh", 1, 16));
	assert.ok(completions.some(c => c.label === "Get"), JSON.stringify(completions));
	change("main.meh", 4, '@inc ./lib\nfn main() { lib.Get( }\n');
	const signature = await result("textDocument/signatureHelp", at("main.meh", 1, 20));
	assert.match(signature.signatures[0].label, /Get\(x:int64\)/);
	change("main.meh", 5, caller.replace("lib.Get", "lib.New"));
	open("lib/never-saved.meh", "@mod lib\nfn New(x:int64) int64 { ret x }\n");
	assert.equal((await result("textDocument/definition", call)).uri, uri("lib/never-saved.meh"));
	send("textDocument/didClose", { textDocument: {uri: uri("lib/never-saved.meh")} });
	await result("meh/indexStats", {});
	assert.ok(diagnostics.get(uri("main.meh")).diagnostics.some(d => d.severity === 1));
	change("main.meh", 6, caller);
	const cancelID = next + 1;
	const cancelled = request("workspace/symbol", {query:"Get"});
	send("$/cancelRequest", {id:cancelID});
	assert.equal((await cancelled).error.code, -32800);
	child.stdin.write("Content-Length: 1\r\n\r\n{");
	await result("meh/indexStats", {});
	assert.ok(protocolErrors.includes(-32700));
	open("lib/other.meh", "@mod lib\nfn Taken(x:int64) int64 { ret x }\n");
	const tuple = "fn pair() int64, int64 { ret 1, 2 }\nfn sum() int64 { left, right = pair(); ret left + right }\n";
	open("locals/tuple.meh", tuple);
	const tupleLine = tuple.split("\n")[1], rightUse = at("locals/tuple.meh", 1, tupleLine.lastIndexOf("right") + 1);
	const localDef = await result("textDocument/definition", rightUse);
	assert.deepEqual(localDef.range.start, {line:1, character:tupleLine.indexOf("right")});
	const highlights = await result("textDocument/documentHighlight", rightUse);
	assert.deepEqual(highlights.map(item => item.range.start), [
		{line:1,character:tupleLine.indexOf("right")}, {line:1,character:tupleLine.lastIndexOf("right")}
	]);
	const localRename = await result("textDocument/rename", {...rightUse,newName:"second"});
	assert.deepEqual(localRename.documentChanges[0].edits.map(e => e.range.start.character), [tupleLine.indexOf("right"), tupleLine.lastIndexOf("right")]);
	send("textDocument/didClose", {textDocument:{uri:uri("locals/tuple.meh")}});
	const collision = await request("textDocument/rename", {...call, newName:"Taken"});
	assert.match(collision.error.message, /collision|binding/); assert.equal(collision.result, undefined);
	fs.writeFileSync(path.join(folder, "lib/arch_windows_x86_64.meh"), "@mod lib\nfn Alias() int64 { ret Get(1) }\n");
	const variant = await request("textDocument/rename", {...call, newName:"Read"});
	assert.match(variant.error.message, /variant/); assert.equal(variant.result, undefined);
	const variants = ["platform_darwin_arm64.meh", "platform_windows_x86_64.meh"];
	for (const file of variants) fs.writeFileSync(path.join(folder,"lib",file), "@mod lib\nfn Platform() int64 { ret 2 }\n");
	change("main.meh", 7, caller.replace("lib.Get(1)", "lib.Platform()"));
	for (const [i,target] of ["darwin/arm64","windows/x86_64"].entries()) {
		send("workspace/didChangeConfiguration", {settings:{meh:{target,stdlib:path.resolve("stdlib")}}});
		const def = await result("textDocument/definition", call);
		assert.equal(def.uri, uri("lib/"+variants[i]));
	}
	send("workspace/didChangeConfiguration", {settings:{meh:{stdlib:path.resolve("stdlib")}}});
	change("main.meh", 8, caller);
	const methods = "@mod types\ninterface Reader { fn Read() int64 }\nclass Box { fn Read() int64 { ret 1 } }\nfn value(box:Box) int64 { ret box.Read() }\n";
	open("methods/types.meh", methods);
	const receiver = await result("textDocument/completion", at("methods/types.meh",3,methods.split("\n")[3].indexOf("box.Read")+4));
	assert.ok(receiver.some(item => item.label === "Read"));
	const ambiguous = await request("textDocument/rename", {...at("methods/types.meh",2,16),newName:"Next"});
	assert.match(ambiguous.error.message, /interface/); assert.equal(ambiguous.result, undefined);
	const before = await result("meh/indexStats", {});
	change("main.meh", 9, caller + "\n");
	await result("meh/indexStats", {});
	const after = await result("meh/indexStats", {});
	await result("textDocument/hover", at("methods/types.meh", 2, 16));
	assert.deepEqual(await result("meh/indexStats", {}), after);
	assert.equal(after.checks, before.checks + 1, "unrelated checks must survive an edit");
	const use = 'fn uses() bool { ret strings.HasPrefix("abc", "a") }';
	open("external/uses.meh", "@inc strings\n"+use+"\n");
	const standardCall = at("external/uses.meh",1,use.indexOf("HasPrefix")+1);
	const standardDefinition = await result("textDocument/definition", standardCall);
	assert.ok(standardDefinition.uri.startsWith(pathToFileURL(path.resolve("stdlib/strings")).href+"/"));
	const readOnly = await request("textDocument/prepareRename", standardCall);
	assert.match(readOnly.error.message, /read-only|outside the workspace/);
	assert.equal(readOnly.result, undefined);
	const secondArgument = await result("textDocument/signatureHelp", at("external/uses.meh",1,use.indexOf('", ')+3));
	assert.equal(secondArgument.activeParameter, 1);
	send("textDocument/didClose", {textDocument:{uri:uri("external/uses.meh")}});
	const compiler = process.env.MEH_TEST_COMPILER;
	if (compiler) {
		for (const name of ["warnings","advisory","clean"]) {
			const dir = "lint-" + name, file = dir + "/main.meh";
			fs.cpSync(path.join("tests/toolchain/fixtures/shape-lint",name),path.join(folder,dir),{recursive:true});
			const src = fs.readFileSync(path.join(folder,file),"utf8");
			open(file, src); await result("meh/indexStats", {});
			const diagnosticsCLI = spawnSync(compiler, ["shape","--lint","--stdlib",path.resolve("stdlib"),path.join(folder,file)], {encoding:"utf8"});
			assert.equal(diagnosticsCLI.status,0,diagnosticsCLI.stderr);
			const expected = Array.from(diagnosticsCLI.stderr.matchAll(/^.*?:\d+:\d+: (warning|advisory): \[([^\]]+)\]/gm), ([,sev,id]) => id+":"+(sev==="warning"?2:3)).sort();
			const actual = diagnostics.get(uri(file)).diagnostics.filter(d=>d.code).map(d=>d.code+":"+d.severity).sort();
			assert.deepEqual(actual, expected);
			send("textDocument/didClose",{textDocument:{uri:uri(file)}});
		}
		for (const [name, settings, flags] of [
			["case_typo", {fixCaseTypos:true}, ["-c"]],
			["paranoid", {paranoid:true}, ["-P"]],
			["missing_inc", {}, []],
			["missing_inc", {formatOnly:true}, ["-F"]]
		]) {
			const content = fs.readFileSync(path.join("tests/syntax",name+".meh"),"utf8"), file = name+".meh";
			fs.writeFileSync(path.join(folder,file),content);
			open(file,content);
			const shaped = spawnSync(compiler,["shape",...flags,path.join(folder,file)],{encoding:"utf8"});
			assert.equal(shaped.status,0,shaped.stderr);
			send("workspace/didChangeConfiguration",{settings:{meh:{shape:settings,stdlib:path.resolve("stdlib")}}});
			const changes = await result("textDocument/formatting",{textDocument:{uri:uri(file)}});
			assert.equal(changes.length ? changes[0].newText : content, fs.readFileSync(path.join(folder,file),"utf8"));
			send("textDocument/didClose",{textDocument:{uri:uri(file)}});
		}
		const file = "format/me.meh", src = "@mod demo\nfn Demo(){answer()}\n";
		fs.mkdirSync(path.join(folder,"format"));
		fs.writeFileSync(path.join(folder,file),src);
		fs.writeFileSync(path.join(folder,"format/sibling.meh"),"@mod demo\nfn Answer() int64 { ret 1 }\n");
		open(file, src);
		for (const [settings, flags] of [[{},[]],[{formatOnly:true},["-F"]],[{fixCaseTypos:true,paranoid:true},["-c","-P"]]]) {
			fs.writeFileSync(path.join(folder,file),src);
			const shaped = spawnSync(compiler,["shape",...flags,path.join(folder,file)],{encoding:"utf8"});
			assert.equal(shaped.status,0,shaped.stderr);
			send("workspace/didChangeConfiguration",{settings:{meh:{shape:settings,stdlib:path.resolve("stdlib")}}});
			const edits = await result("textDocument/formatting", {textDocument:{uri:uri(file)}});
			assert.equal(edits.length ? edits[0].newText : src, fs.readFileSync(path.join(folder,file),"utf8"));
		}
		send("textDocument/didClose",{textDocument:{uri:uri(file)}});
		const regressFile = "format/regress.meh";
		const regressSrc = "@inc runtime\n\nfn tickLoop(stop:chan[bool], ticker:chan[int64])\n{\n\tbuf = bytesReserve(4096)\n\tprintln(len(buf))\n\tstopSignal = false\n\ttickValue = int64(0)\n\tselect\n\t{\n\t\tcase stopSignal = <-stop: { ret }\n\t\tcase tickValue = <-ticker: { println(tickValue) }\n\t}\n}\n";
		fs.writeFileSync(path.join(folder, regressFile), regressSrc);
		open(regressFile, regressSrc);
		send("workspace/didChangeConfiguration",{settings:{meh:{shape:{},stdlib:path.resolve("stdlib")}}});
		const regressEdits = await result("textDocument/formatting", {textDocument:{uri:uri(regressFile)}});
		const regressOut = regressEdits.length ? regressEdits[0].newText : regressSrc;
		assert.ok(regressOut.includes("bytesReserve(4096)") && !regressOut.includes("runtime.bytesReserve"), regressOut);
		assert.ok(regressOut.includes("case stopSignal = <- stop:\n\t\t{\n\t\t\tret\n\t\t}"), regressOut);
		change(regressFile, 2, regressOut);
		await result("meh/indexStats", {});
		assert.ok(!diagnostics.get(uri(regressFile)).diagnostics.some(d => d.severity === 1), JSON.stringify(diagnostics.get(uri(regressFile))));
		send("textDocument/didClose",{textDocument:{uri:uri(regressFile)}});
	}
	fs.unlinkSync(path.join(folder, "lib/api.meh"));
	send("workspace/didChangeWatchedFiles", {changes:[{uri:uri("lib/api.meh"),type:3}]});
	await result("meh/indexStats", {});
	assert.ok(diagnostics.get(uri("main.meh")).diagnostics.some(d => d.severity === 1));
	const secondRoot = fs.mkdtempSync(path.join(process.env.TMPDIR || "/tmp/meh-build", "meh-second-")), secondUri = pathToFileURL(secondRoot).href;
	fs.writeFileSync(path.join(secondRoot,"extra.meh"),"fn AddedFolder() {}\n");
	send("workspace/didChangeWorkspaceFolders",{event:{added:[{uri:secondUri,name:"second"}],removed:[]}});
	assert.ok((await result("workspace/symbol",{query:"AddedFolder"})).some(item => item.name === "AddedFolder"));
	const dirtyUri = "untitled:" + path.join(secondRoot, "New.meh").replaceAll(" ","%20");
	send("textDocument/didOpen",{textDocument:{uri:dirtyUri,languageId:"meh",version:1,text:"fn NewFile()\n{\n\tx = 2\n}\n"}});
	const outline = await result("textDocument/documentSymbol",{textDocument:{uri:dirtyUri}});
	assert.equal(outline[0].name, "NewFile");
	const folds = await result("textDocument/foldingRange",{textDocument:{uri:dirtyUri}});
	assert.ok(folds.some(fold => fold.startLine === 0 && fold.endLine === 3), JSON.stringify(folds));
	send("textDocument/didClose",{textDocument:{uri:dirtyUri}});
	send("workspace/didChangeWorkspaceFolders",{event:{added:[],removed:[{uri:secondUri,name:"second"}]}});
	assert.deepEqual(await result("workspace/symbol",{query:"AddedFolder"}),[]);
	fs.rmSync(secondRoot,{recursive:true,force:true});
	await require("./match-chain")({ folder, uri, open, send, result, diagnostics, compiler });
	const grouped = "grouped/arm64/object/output.meh";
	const output = "@mod mehc\nfn Output() int64 { ret code() }\n";
	fs.mkdirSync(path.dirname(path.join(folder, grouped)), {recursive:true});
	fs.writeFileSync(path.join(folder, "grouped/sources.meh"), "@mod mehc\n@inc ./arm64/object\n");
	fs.writeFileSync(path.join(folder, "grouped/private.meh"), "@mod mehc\nfn code() int64 { ret 7 }\n");
	fs.writeFileSync(path.join(folder, grouped), output);
	open(grouped, output);
	const groupedCall = at(grouped, 1, output.split("\n")[1].indexOf("code"));
	assert.equal((await result("textDocument/definition", groupedCall)).uri, uri("grouped/private.meh"));
	assert.ok(!diagnostics.get(uri(grouped)).diagnostics.some(d => d.severity === 1));
	change(grouped, 2, output.replace("code()", "false"));
	await result("meh/indexStats", {});
	assert.ok(diagnostics.get(uri(grouped)).diagnostics.some(d => d.severity === 1 && d.range.start.line === 1));
	change(grouped, 3, output);
	assert.equal((await result("textDocument/definition", groupedCall)).uri, uri("grouped/private.meh"));
	assert.ok(!diagnostics.get(uri(grouped)).diagnostics.some(d => d.severity === 1));
	assert.equal(fs.readFileSync(path.join(folder, grouped), "utf8"), output);
	await result("shutdown", {}); finished = true; send("exit", {}); child.stdin.end();
	console.log("mehlange framed stdio: ok");
}
async function benchmark() {
	const { performance } = require("node:perf_hooks");
	const root = path.resolve("mehc"), file = path.join(root, "check.meh");
	const source = fs.readFileSync(file, "utf8"), fileUri = pathToFileURL(file).href;
	const line = source.split("\n").findIndex(line => line.startsWith("fn workspaceRoot("));
	const params = {textDocument:{uri:fileUri}, position:{line,character:5}};
	await result("initialize", {rootUri:pathToFileURL(root).href, initializationOptions:{stdlib:path.resolve("stdlib")}});
	const started = performance.now();
	send("textDocument/didOpen", {textDocument:{uri:fileUri,languageId:"meh",version:1,text:source}});
	const cold = await result("meh/indexStats", {});
	const coldMs = performance.now() - started;
	console.log(JSON.stringify({coldMs,cold}));
	const latencies = {};
	for (const method of ["hover", "completion"]) {
		const samples = [];
		for (let i = 0; i < 5; i++) {
			const start = performance.now();
			await result("textDocument/" + method, params);
			samples.push(performance.now() - start);
		}
		latencies[method] = samples.sort((a,b) => a-b)[2];
	}
	assert.deepEqual(await result("meh/indexStats", {}), cold);
	const changed = performance.now();
	send("textDocument/didChange", {textDocument:{uri:fileUri,version:2},contentChanges:[{text:source + "\n// editor benchmark\n"}]});
	await result("meh/indexStats", {});
	assert.equal(diagnostics.get(fileUri).version, 2);
	console.log(JSON.stringify({coldMs, editToDiagnosticsMs:performance.now()-changed, medianMs:latencies, cold},null,2));
	await result("shutdown", {}); finished = true; send("exit", {}); child.stdin.end();
}

(process.argv.includes("--benchmark") ? benchmark() : main()).catch(error => { console.error(error); child.kill(); process.exitCode = 1; }).finally(() => {
	clearTimeout(timeout); fs.rmSync(folder, { recursive: true, force: true });
});
