// Zero-dependency browser and Node.js loader + WASI Preview 1 shim for
// WebAssembly modules compiled by mehc --target wasi/wasm32.

const encoder = new TextEncoder();
const decoder = new TextDecoder();

export class WasiExit extends Error {
	constructor(code) {
		super(`WASI process exited with code ${code}`);
		this.name = "WasiExit";
		this.code = code;
	}
}

/**
 * Create a lightweight WASI Preview 1 import object backed by browser/Web APIs.
 * Call `shim.bindMemory(instance.exports.memory)` once the module is instantiated.
 */
export function createWasiShim(options = {}) {
	const stdout = options.stdout || ((text) => console.log(text.replace(/\n$/, "")));
	const stderr = options.stderr || ((text) => console.error(text.replace(/\n$/, "")));
	const args = Array.isArray(options.args) ? options.args : [];
	const envObj = options.env && typeof options.env === "object" ? options.env : {};
	const envList = Object.entries(envObj).map(([k, v]) => `${k}=${v}`);
	const onExit = options.onExit || null;

	let memory = null;
	const bindMemory = (mem) => {
		memory = mem;
	};

	const view = () => new DataView(memory.buffer);
	const bytes = () => new Uint8Array(memory.buffer);

	const writeStringsTable = (list, ptrsAddr, bufAddr) => {
		const dv = view();
		const mem = bytes();
		let cursor = bufAddr;
		for (let i = 0; i < list.length; i++) {
			dv.setUint32(ptrsAddr + i * 4, cursor, true);
			const encoded = encoder.encode(list[i]);
			mem.set(encoded, cursor);
			mem[cursor + encoded.length] = 0;
			cursor += encoded.length + 1;
		}
	};

	const sizesOf = (list) => {
		let total = 0;
		for (const s of list) {
			total += encoder.encode(s).length + 1;
		}
		return total;
	};

	const wasi_snapshot_preview1 = {
		fd_write(fd, iovsPtr, iovsLen, nwrittenPtr) {
			const dv = view();
			const mem = bytes();
			let total = 0;
			let text = "";
			for (let i = 0; i < iovsLen; i++) {
				const ptr = dv.getUint32(iovsPtr + i * 8, true);
				const len = dv.getUint32(iovsPtr + i * 8 + 4, true);
				if (len > 0) {
					text += decoder.decode(mem.subarray(ptr, ptr + len), { stream: i + 1 < iovsLen });
					total += len;
				}
			}
			if (total > 0) {
				if (fd === 1) stdout(text);
				else if (fd === 2) stderr(text);
			}
			dv.setUint32(nwrittenPtr, total, true);
			return 0;
		},

		fd_read(_fd, _iovsPtr, _iovsLen, nreadPtr) {
			view().setUint32(nreadPtr, 0, true);
			return 0;
		},

		fd_close(_fd) {
			return 0;
		},

		proc_exit(code) {
			if (onExit) {
				onExit(code);
			}
			throw new WasiExit(code);
		},

		clock_time_get(clockId, _precision, outPtr) {
			let ns;
			if (clockId === 1 && typeof performance !== "undefined" && typeof performance.now === "function") {
				ns = BigInt(Math.round(performance.now() * 1e6));
			} else {
				ns = BigInt(Date.now()) * 1000000n;
			}
			view().setBigUint64(outPtr, ns, true);
			return 0;
		},

		random_get(bufPtr, bufLen) {
			const out = bytes().subarray(bufPtr, bufPtr + bufLen);
			if (typeof globalThis.crypto !== "undefined" && typeof globalThis.crypto.getRandomValues === "function") {
				globalThis.crypto.getRandomValues(out);
			} else {
				for (let i = 0; i < out.length; i++) {
					out[i] = (Math.random() * 256) | 0;
				}
			}
			return 0;
		},

		args_sizes_get(argcPtr, bufSizePtr) {
			const dv = view();
			dv.setUint32(argcPtr, args.length, true);
			dv.setUint32(bufSizePtr, sizesOf(args), true);
			return 0;
		},

		args_get(argvPtr, argvBufPtr) {
			writeStringsTable(args, argvPtr, argvBufPtr);
			return 0;
		},

		environ_sizes_get(countPtr, bufSizePtr) {
			const dv = view();
			dv.setUint32(countPtr, envList.length, true);
			dv.setUint32(bufSizePtr, sizesOf(envList), true);
			return 0;
		},

		environ_get(environPtr, environBufPtr) {
			writeStringsTable(envList, environPtr, environBufPtr);
			return 0;
		},
	};

	return {
		imports: { wasi_snapshot_preview1 },
		bindMemory,
	};
}

/**
 * Load and initialise a Meh WebAssembly module.
 * `source` may be a URL string, Response, ArrayBuffer, or Uint8Array.
 */
export async function loadMehWasm(source, options = {}) {
	const shim = createWasiShim(options);
	const extraImports = options.imports || {};
	const importObject = { ...shim.imports, ...extraImports };

	let result;
	if (typeof source === "string") {
		const resp = await fetch(source);
		if (!resp.ok) {
			throw new Error(`Failed to fetch WebAssembly module '${source}': HTTP ${resp.status}`);
		}
		if (typeof WebAssembly.instantiateStreaming === "function") {
			try {
				result = await WebAssembly.instantiateStreaming(resp.clone(), importObject);
			} catch {
				const buf = await resp.arrayBuffer();
				result = await WebAssembly.instantiate(buf, importObject);
			}
		} else {
			const buf = await resp.arrayBuffer();
			result = await WebAssembly.instantiate(buf, importObject);
		}
	} else if (typeof Response !== "undefined" && source instanceof Response) {
		const buf = await source.arrayBuffer();
		result = await WebAssembly.instantiate(buf, importObject);
	} else {
		result = await WebAssembly.instantiate(source, importObject);
	}

	const { instance, module } = result;
	const ex = instance.exports;
	shim.bindMemory(ex.memory);

	if (typeof ex._initialize === "function") {
		ex._initialize();
	} else if (typeof ex.meh_init === "function") {
		ex.meh_init();
	}

	if (options.runStart && typeof ex._start === "function") {
		ex._start();
	}

	function writeString(jsStr) {
		const raw = encoder.encode(String(jsStr));
		const buf = ex.meh_alloc(raw.length > 0 ? raw.length : 1);
		if (raw.length > 0) {
			new Uint8Array(ex.memory.buffer, buf, raw.length).set(raw);
		}
		const mehStr = ex.meh_str_new(buf, raw.length);
		ex.meh_free(buf);
		return mehStr;
	}

	function readString(mehStr) {
		if (!mehStr) return "";
		const ptr = ex.meh_str_ptr(mehStr);
		const len = ex.meh_str_len(mehStr);
		if (len <= 0) return "";
		return decoder.decode(new Uint8Array(ex.memory.buffer, ptr, len));
	}

	function releaseString(mehStr) {
		if (mehStr && typeof ex.meh_str_release === "function") {
			ex.meh_str_release(mehStr);
		}
	}

	function callString(fnName, ...fnArgs) {
		const fn = ex[fnName];
		if (typeof fn !== "function") {
			throw new Error(`Meh WASM export '${fnName}' not found`);
		}
		const owned = [];
		const wasmArgs = fnArgs.map((a) => {
			if (typeof a === "string") {
				const ptr = writeString(a);
				owned.push(ptr);
				return ptr;
			}
			return a;
		});
		try {
			const res = fn(...wasmArgs);
			const text = readString(res);
			releaseString(res);
			return text;
		} finally {
			for (const ptr of owned) {
				releaseString(ptr);
			}
		}
	}

	return {
		instance,
		module,
		exports: ex,
		memory: ex.memory,
		writeString,
		readString,
		releaseString,
		callString,
		start() {
			if (typeof ex._start === "function") {
				ex._start();
			}
		},
	};
}
