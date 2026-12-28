# Meh WASM Calculator Example

A minimalist HTTP server written in Meh (`stdlib/http`) serving a browser calculator whose expression evaluator is compiled directly from Meh to WebAssembly (`--target wasi/wasm32`) with zero external toolchains or JS dependencies.

## Build & Run

From `examples/wasm/calculator/`:

```sh
# 1. Compile the Meh calculator engine to WebAssembly and emit the JS loader shim
mehc build calc/calc.meh --target wasi/wasm32 --emit-shim -F -o web/calc.wasm

# 2. Build the native Meh HTTP server
mehc build server.meh -F -o calc-server

# 3. Start the server (default port 8080, or pass a custom port)
./calc-server 8080
```

Then open <http://127.0.0.1:8080> in a browser.
