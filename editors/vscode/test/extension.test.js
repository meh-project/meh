"use strict";

const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { terminalOptions, parseDiagnostics, runWithInput } = require("../command.js");
const { parse, KIND } = require("../symbols.js");

async function main() {

const binary = "/tmp/meh compiler; harmless-looking-argument";
const source = "/tmp/project/file name;$(touch nope).meh";
const args = ["build", source];
const terminal = terminalOptions(binary, args, "/tmp/project");

assert.strictEqual(terminal.shellPath, binary);
assert.deepStrictEqual(terminal.shellArgs, args);
assert.strictEqual(terminal.cwd, "/tmp/project");
assert.strictEqual(Object.prototype.hasOwnProperty.call(terminal, "sendText"), false);

assert.deepStrictEqual(terminalOptions("mehc", ["run", "main.meh"]).shellArgs, ["run", "main.meh"]);
assert.deepStrictEqual(terminalOptions("mehc", ["test", "main.meh"]).shellArgs, ["test", "main.meh"]);
assert.deepStrictEqual(terminalOptions("mehc", ["bench", "main.meh"]).shellArgs, ["bench", "main.meh"]);

const output = [
	`${source}:7:3: error: bad thing`,
	`${source}:9:1: warning: questionable thing`,
	`/tmp/project/other.meh:2:1: error: unrelated`,
	"not a diagnostic"
].join("\n");
assert.deepStrictEqual(parseDiagnostics(output, source), [
	{ line: 7, column: 3, severity: "error", message: "bad thing" },
	{ line: 9, column: 1, severity: "warning", message: "questionable thing" }
]);

const formatted = await runWithInput(process.execPath, ["-e", "process.stdin.pipe(process.stdout)"], "mut value = 1\n");
assert.strictEqual(formatted.code, 0);
assert.strictEqual(formatted.stdout, "mut value = 1\n");
assert.strictEqual(formatted.stderr, "");

const failed = await runWithInput(process.execPath, ["-e", "process.stderr.write('shape failed'); process.exit(3)"], "input");
assert.strictEqual(failed.code, 3);
assert.strictEqual(failed.stderr, "shape failed");

const sourceText = [
	"@inc os",
	"@manual",
	"const Limit:int64 = 2",
	"mut calls:int64 = 0",
	"fn Identity[T:Windowing](value:T) T { ret value }",
	"variant Result[T] {",
	"\tOK(value:T)",
	"\tErr(reason:error)",
	"}",
	"capability Windowing { Named Resizable }",
	"class Outer { fn Method() {} }"
].join("\n");
const symbols = parse(sourceText);
assert.deepStrictEqual(symbols.map((symbol) => symbol.name), ["Limit", "calls", "Identity", "Result", "Windowing", "Outer"]);
assert.strictEqual(symbols[0].kind, KIND.CONSTANT);
assert.strictEqual(symbols[1].kind, KIND.VARIABLE);
assert.strictEqual(symbols[3].kind, KIND.VARIANT);
assert.deepStrictEqual(symbols[3].children.map((symbol) => symbol.name), ["OK", "Err"]);
assert.strictEqual(symbols[3].children[0].kind, KIND.VARIANT_CASE);
assert.strictEqual(symbols[4].kind, KIND.CAPABILITY);
assert.deepStrictEqual(symbols[5].children.map((symbol) => symbol.name), ["Method"]);

const typeSource = [
	"struct Point { x:int64 }",
	"union Value { number:int64 }",
	"interface Reader {",
	"\tfn Read(size:int64) []byte",
	"\tfn Close() error",
	"}",
	"extend class File { fn Read(size:int64) []byte {} }",
	"extern fn NativeRead(size:int64) int64",
	"fn After() {}"
].join("\n");
const types = parse(typeSource);
assert.deepStrictEqual(types.map(({ name, kind }) => [name, kind]), [
	["Point", KIND.STRUCT], ["Value", KIND.UNION], ["Reader", KIND.INTERFACE],
	["File", KIND.EXTEND], ["NativeRead", KIND.FUNCTION], ["After", KIND.FUNCTION]
]);
assert.deepStrictEqual(types.slice(0, 4).map(({ children }) => children.map(({ name, kind, detail }) => [name, kind, detail])), [
	[["x", KIND.FIELD, "int64"]],
	[["number", KIND.FIELD, "int64"]],
	[["Read", KIND.METHOD, "(size:int64) []byte"], ["Close", KIND.METHOD, "() error"]],
	[["Read", KIND.METHOD, "(size:int64) []byte"]]
]);
assert.strictEqual(typeSource.slice(types[3].start, types[3].end), "extend class File { fn Read(size:int64) []byte {} }");
assert.strictEqual(typeSource.slice(types[4].start, types[4].end).trimEnd(), "extern fn NativeRead(size:int64) int64");

const grammar = JSON.parse(fs.readFileSync(path.join(__dirname, "../syntaxes/meh.tmLanguage.json"), "utf8"));
assert.ok(grammar.repository.directives.match.includes("inc|use|link|asm|embed|manual|auto|unsafe|build"));
const directivePattern = new RegExp(grammar.repository.directives.match);
assert.ok(directivePattern.test("@inc strings"));
assert.ok(!directivePattern.test("@dot strings"));
assert.ok(grammar.repository.keywords.match.includes("mut|fn") && grammar.repository.keywords.match.includes("variant|capability") && grammar.repository.keywords.match.includes("wait|has"));
assert.ok(grammar.repository.operators.patterns[0].match.includes("<<=") && grammar.repository.operators.patterns[0].match.includes("%="));
assert.ok(JSON.stringify(grammar.repository.strings).includes("e|n|r|t"));

console.log("vscode helpers: ok");
}

main().catch((error) => {
	console.error(error.stack || error);
	process.exitCode = 1;
});
