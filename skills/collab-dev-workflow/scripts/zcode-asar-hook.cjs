'use strict';

// Preload hook for running macOS ZCode.app's bundled zcode.cjs under ELECTRON_RUN_AS_NODE=1.
// Node's ESM import() ignores NODE_PATH, so this resolves @napi-rs/keyring from app.asar.
const moduleApi = require('node:module');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const asarNodeModules = process.env.ZCODE_ASAR_NODE_MODULES;
if (asarNodeModules && typeof moduleApi.registerHooks === 'function') {
  const keyringEntry = pathToFileURL(
    path.join(asarNodeModules, '@napi-rs', 'keyring', 'index.js')
  ).href;
  moduleApi.registerHooks({
    resolve(specifier, context, nextResolve) {
      if (specifier === '@napi-rs/keyring') {
        return { url: keyringEntry, shortCircuit: true };
      }
      return nextResolve(specifier, context);
    },
  });
}
