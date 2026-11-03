// Outline symbols for the Meh extension. Scans a Meh document into a tree of
// plain objects { name, detail, kind, start, end, nameStart, nameEnd,
// children } where positions are character offsets into the source. No vscode
// dependency, so the scanner runs standalone in tests; extension.js maps the
// result onto vscode.DocumentSymbol.

"use strict";

// Kinds used by the scanner; extension.js maps them to vscode.SymbolKind.
const KIND = {
	FUNCTION: "function",
	METHOD: "method",
	CLASS: "class",
	STRUCT: "struct",
	UNION: "union",
	ENUM: "enum",
	ENUM_MEMBER: "enummember",
	VARIANT: "variant",
	VARIANT_CASE: "variantcase",
	CAPABILITY: "capability",
	CONSTANT: "constant",
	VARIABLE: "variable",
	INTERFACE: "interface",
	EXTEND: "extend",
	FIELD: "field"
};

function isIdent(token) {
	return token && /^[A-Za-z_][A-Za-z0-9_]*$/.test(token.text);
}

function tokenize(text) {
	const tokens = [];
	let i = 0;
	const n = text.length;
	let line = 0;
	while (i < n) {
		const c = text[i];
		if (c === "\n") {
			line += 1;
			i += 1;
			continue;
		}
		if (/\s/.test(c)) {
			i += 1;
			continue;
		}
		if (c === "/" && text[i + 1] === "/") {
			while (i < n && text[i] !== "\n") i += 1;
			continue;
		}
		if (c === '"' || c === "'") {
			const quote = c;
			i += 1;
			while (i < n && text[i] !== quote) {
				if (text[i] === "\\") i += 1;
				i += 1;
			}
			i += 1;
			continue;
		}
		if (/[A-Za-z_]/.test(c)) {
			const start = i;
			while (i < n && /[A-Za-z0-9_]/.test(text[i])) i += 1;
			tokens.push({ text: text.slice(start, i), start, end: i, line });
			continue;
		}
		if (/[0-9]/.test(c)) {
			while (i < n && /[0-9a-zA-Z_.]/.test(text[i])) i += 1;
			continue;
		}
		tokens.push({ text: c, start: i, end: i + 1, line });
		i += 1;
	}
	return tokens;
}

// Returns the index of the token that closes the brace opened at openIdx.
function matchBrace(tokens, openIdx) {
	let depth = 0;
	for (let j = openIdx; j < tokens.length; j += 1) {
		if (tokens[j].text === "{") {
			depth += 1;
		} else if (tokens[j].text === "}") {
			depth -= 1;
			if (depth === 0) return j;
		}
	}
	return tokens.length - 1;
}

function span(startToken, endToken) {
	return {
		start: startToken.start,
		end: endToken.end,
		nameStart: startToken.start,
		nameEnd: startToken.end,
		children: []
	};
}

// Parses one function or method starting at the 'fn' token (index i).
// Returns { symbol, next } or null when 'fn' starts an anonymous function.
// opts.noBody marks interface methods, which have no { } body.
function parseFunction(tokens, i, opts, text) {
	const nameTok = tokens[i + 1];
	if (!nameTok || !isIdent(nameTok)) return null;
	const startTok = tokens[i];
	// Interface methods and extern declarations have no { } body; they end at
	// the line boundary (a signature never spans lines in these forms).
	const stopTexts = ["{", ";", "}"];
	let depth = 0;
	let bodyOpen = -1;
	let terminator = -1;
	let j = i + 2;
	for (; j < tokens.length; j += 1) {
		const t = tokens[j];
		if (t.text === "(" || t.text === "[") {
			depth += 1;
		} else if (t.text === ")" || t.text === "]") {
			depth -= 1;
		} else if (opts.noBody && t.line > startTok.line) {
			terminator = j;
			break;
		} else if (depth === 0 && stopTexts.indexOf(t.text) >= 0) {
			if (t.text === "{") {
				bodyOpen = j;
			} else {
				terminator = j;
			}
			break;
		}
	}
	let end;
	let next;
	if (bodyOpen >= 0) {
		const closeIdx = matchBrace(tokens, bodyOpen);
		end = tokens[closeIdx].end;
		next = closeIdx + 1;
	} else if (terminator >= 0) {
		end = tokens[terminator].start;
		next = opts.noBody ? terminator : terminator + 1;
	} else {
		end = tokens[tokens.length - 1].end;
		next = tokens.length;
	}
	const endToken = terminator >= 0 ? tokens[terminator] : (bodyOpen >= 0 ? tokens[bodyOpen] : nameTok);
	const symbol = span(startTok, endToken);
	symbol.start = startTok.start;
	symbol.end = end;
	symbol.nameStart = nameTok.start;
	symbol.nameEnd = nameTok.end;
	symbol.name = nameTok.text;
	symbol.kind = opts.method ? KIND.METHOD : KIND.FUNCTION;
	const sigEnd = terminator >= 0 ? tokens[terminator].start : (bodyOpen >= 0 ? tokens[bodyOpen].start : end);
	symbol.detail = text.slice(nameTok.end, sigEnd).replace(/\s+/g, " ").trim();
	return { symbol, next };
}

// Parses class/struct/union bodies: fields and methods.
function parseTypeBody(tokens, bodyOpen, closeIdx, text) {
	const children = [];
	let k = bodyOpen + 1;
	while (k < closeIdx) {
		const t = tokens[k];
		if (t.text === "fn") {
			const r = parseFunction(tokens, k, { method: true }, text);
			if (r) {
				children.push(r.symbol);
				k = r.next;
				continue;
			}
			k += 1;
			continue;
		}
		if (isIdent(t) && k + 1 < closeIdx && tokens[k + 1].text === ":") {
			let j = k + 1;
			while (j < closeIdx && tokens[j].line === t.line && tokens[j].text !== "{" && tokens[j].text !== "}") j += 1;
			const field = span(t, tokens[j - 1]);
			field.name = t.text;
			field.kind = KIND.FIELD;
			field.detail = tokens.slice(k + 1, j).map((x) => x.text).join("").replace(/^:/, "").trim();
			children.push(field);
			k = j;
			continue;
		}
		k += 1;
	}
	return children;
}

function parseType(tokens, i, text) {
	const kwTok = tokens[i];
	const nameTok = tokens[i + 1];
	let j = i + 2;
	while (j < tokens.length && tokens[j].text !== "{") j += 1;
	const bodyOpen = j;
	const closeIdx = matchBrace(tokens, bodyOpen);
	const symbol = span(kwTok, tokens[closeIdx]);
	symbol.name = nameTok ? nameTok.text : "";
	symbol.kind = kwTok.text === "class" ? KIND.CLASS : kwTok.text === "union" ? KIND.UNION : KIND.STRUCT;
	symbol.detail = kwTok.text;
	symbol.children = parseTypeBody(tokens, bodyOpen, closeIdx, text);
	return { symbol, next: closeIdx + 1 };
}

function parseEnum(tokens, i) {
	const kwTok = tokens[i];
	const nameTok = tokens[i + 1];
	let j = i + 2;
	while (j < tokens.length && tokens[j].text !== "{") j += 1;
	const bodyOpen = j;
	const closeIdx = matchBrace(tokens, bodyOpen);
	const children = [];
	let k = bodyOpen + 1;
	while (k < closeIdx) {
		const t = tokens[k];
		if (isIdent(t)) {
			const member = span(t, t);
			member.name = t.text;
			member.kind = KIND.ENUM_MEMBER;
			member.detail = "";
			if (k + 1 < closeIdx && tokens[k + 1].text === "=") {
				k += 2;
				if (k < closeIdx) {
					member.end = tokens[k].end;
					member.detail = "= " + tokens[k].text;
				}
			}
			children.push(member);
		}
		k += 1;
	}
	const symbol = span(kwTok, tokens[closeIdx]);
	symbol.name = nameTok ? nameTok.text : "";
	symbol.kind = KIND.ENUM;
	symbol.detail = "enum";
	symbol.children = children;
	return { symbol, next: closeIdx + 1 };
}

function parseVariant(tokens, i) {
	const kwTok = tokens[i];
	const nameTok = tokens[i + 1];
	let j = i + 2;
	while (j < tokens.length && tokens[j].text !== "{") j += 1;
	if (j === tokens.length) return null;
	const closeIdx = matchBrace(tokens, j);
	const children = [];
	let line = -1;
	for (let k = j + 1; k < closeIdx; k += 1) {
		const t = tokens[k];
		if (t.line === line || !isIdent(t)) continue;
		line = t.line;
		const item = span(t, t);
		item.name = t.text;
		item.kind = KIND.VARIANT_CASE;
		item.detail = "";
		let end = k + 1;
		if (tokens[end] && tokens[end].text === "(") {
			let depth = 0;
			for (; end < closeIdx; end += 1) {
				if (tokens[end].text === "(") depth += 1;
				if (tokens[end].text === ")" && --depth === 0) {
					item.end = tokens[end].end;
					item.detail = tokens.slice(k + 1, end + 1).map((x) => x.text).join("");
					break;
				}
			}
		}
		children.push(item);
	}
	const symbol = span(kwTok, tokens[closeIdx]);
	symbol.name = nameTok ? nameTok.text : "";
	symbol.kind = KIND.VARIANT;
	symbol.detail = "variant";
	symbol.children = children;
	return { symbol, next: closeIdx + 1 };
}

function parseCapability(tokens, i) {
	const kwTok = tokens[i];
	const nameTok = tokens[i + 1];
	let j = i + 2;
	while (j < tokens.length && tokens[j].text !== "{") j += 1;
	if (j === tokens.length) return null;
	const closeIdx = matchBrace(tokens, j);
	const symbol = span(kwTok, tokens[closeIdx]);
	symbol.name = nameTok ? nameTok.text : "";
	symbol.kind = KIND.CAPABILITY;
	symbol.detail = "capability";
	return { symbol, next: closeIdx + 1 };
}

function parseDeclaration(tokens, i, kind) {
	const kwTok = tokens[i];
	const nameTok = tokens[i + 1];
	if (!isIdent(nameTok)) return null;
	let j = i + 2;
	while (j < tokens.length && tokens[j].line === kwTok.line) j += 1;
	const endTok = tokens[Math.max(i + 1, j - 1)];
	const symbol = span(kwTok, endTok);
	symbol.name = nameTok.text;
	symbol.nameStart = nameTok.start;
	symbol.nameEnd = nameTok.end;
	symbol.kind = kind;
	symbol.detail = kind === KIND.CONSTANT ? "const" : "mut";
	return { symbol, next: j };
}

function parseInterface(tokens, i, text) {
	const kwTok = tokens[i];
	const nameTok = tokens[i + 1];
	let j = i + 2;
	while (j < tokens.length && tokens[j].text !== "{") j += 1;
	const bodyOpen = j;
	const closeIdx = matchBrace(tokens, bodyOpen);
	const children = [];
	let k = bodyOpen + 1;
	while (k < closeIdx) {
		if (tokens[k].text === "fn") {
			const r = parseFunction(tokens, k, { method: true, noBody: true }, text);
			if (r) {
				children.push(r.symbol);
				k = r.next;
				continue;
			}
		}
		k += 1;
	}
	const symbol = span(kwTok, tokens[closeIdx]);
	symbol.name = nameTok ? nameTok.text : "";
	symbol.kind = KIND.INTERFACE;
	symbol.detail = "interface";
	symbol.children = children;
	return { symbol, next: closeIdx + 1 };
}

function parseExtend(tokens, i, text) {
	const kwTok = tokens[i];
	const classTok = tokens[i + 1];
	const nameTok = tokens[i + 2];
	if (!classTok || classTok.text !== "class" || !nameTok || !isIdent(nameTok)) return null;
	let j = i + 3;
	while (j < tokens.length && tokens[j].text !== "{") j += 1;
	const bodyOpen = j;
	const closeIdx = matchBrace(tokens, bodyOpen);
	const symbol = span(kwTok, tokens[closeIdx]);
	symbol.name = nameTok.text;
	symbol.kind = KIND.EXTEND;
	symbol.detail = "extend class";
	symbol.children = parseTypeBody(tokens, bodyOpen, closeIdx, text);
	return { symbol, next: closeIdx + 1 };
}

// Skips a top-level @directive (and anything else on its line).
function skipDirective(tokens, i) {
	const line = tokens[i].line;
	let j = i + 1;
	while (j < tokens.length && tokens[j].line === line) j += 1;
	return j;
}

function parse(text) {
	const tokens = tokenize(text);
	const symbols = [];
	let i = 0;
	while (i < tokens.length) {
		const t = tokens[i];
		if (t.text === "@") {
			i = skipDirective(tokens, i);
			continue;
		}
		if (t.text === "extern") {
			// extern fn name(...): no body; treat as a function.
			const r = parseFunction(tokens, i + 1, { noBody: true }, text);
			if (r && r.next > i + 1) {
				const s = r.symbol;
				s.start = t.start;
				symbols.push(s);
				i = r.next;
				continue;
			}
			i += 1;
			continue;
		}
		if (t.text === "fn") {
			const r = parseFunction(tokens, i, {}, text);
			if (r) {
				symbols.push(r.symbol);
				i = r.next;
				continue;
			}
			i += 1;
			continue;
		}
		if (t.text === "class" || t.text === "struct" || t.text === "union") {
			const r = parseType(tokens, i, text);
			symbols.push(r.symbol);
			i = r.next;
			continue;
		}
		if (t.text === "enum") {
			const r = parseEnum(tokens, i);
			symbols.push(r.symbol);
			i = r.next;
			continue;
		}
		if (t.text === "variant") {
			const r = parseVariant(tokens, i);
			if (r) {
				symbols.push(r.symbol);
				i = r.next;
				continue;
			}
		}
		if (t.text === "capability") {
			const r = parseCapability(tokens, i);
			if (r) {
				symbols.push(r.symbol);
				i = r.next;
				continue;
			}
		}
		if (t.text === "const" || t.text === "mut") {
			const r = parseDeclaration(tokens, i, t.text === "const" ? KIND.CONSTANT : KIND.VARIABLE);
			if (r) {
				symbols.push(r.symbol);
				i = r.next;
				continue;
			}
		}
		if (t.text === "interface") {
			const r = parseInterface(tokens, i, text);
			symbols.push(r.symbol);
			i = r.next;
			continue;
		}
		if (t.text === "extend") {
			const r = parseExtend(tokens, i, text);
			if (r) {
				symbols.push(r.symbol);
				i = r.next;
				continue;
			}
			i += 1;
			continue;
		}
		i += 1;
	}
	return symbols;
}

module.exports = { parse, KIND };
