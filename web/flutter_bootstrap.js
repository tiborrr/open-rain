{{flutter_js}}
{{flutter_build_config}}

// WebAssembly is faster than JavaScript, but Flutter 3.50 uses it by default only
// in Chromium. Safari can run it from version 26.2; older browsers get JavaScript.
// Firefox (`gecko`) can from 147, but we have not tested that yet.
_flutter.loader.load({
  config: {
    wasmAllowList: { blink: true, webkit: true, gecko: false },
  },
});
