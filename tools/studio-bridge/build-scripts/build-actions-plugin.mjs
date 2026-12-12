// Builds plugins/studio-bridge-actions-plugin into the managed plugin the CLI
// installs on connect, so running studio-bridge needs neither Rojo nor Lune.
// Runs after tsc, since it builds with the compiled managed plugin builder.

import * as fs from 'fs/promises';
import * as path from 'path';
import { fileURLToPath } from 'url';
import { buildManagedPluginAsync } from '../dist/src/plugin/managed-plugin-builder.js';
import { createActionManifestAsync } from '../dist/src/plugin/actions-plugin-manifest.js';
import {
  ACTIONS_PLUGIN_BUILD_DIR,
  ACTIONS_PLUGIN_MODEL_FILE,
  ACTIONS_PLUGIN_INFO_FILE,
} from '../dist/src/plugin/actions-plugin.js';

const packageRoot = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const projectDir = path.join(
  packageRoot,
  '..',
  '..',
  'plugins',
  'studio-bridge-actions-plugin'
);
const outputDir = path.join(packageRoot, ACTIONS_PLUGIN_BUILD_DIR);

const build = await buildManagedPluginAsync(projectDir);
const actions = await createActionManifestAsync(projectDir);

await fs.mkdir(outputDir, { recursive: true });
await fs.writeFile(path.join(outputDir, ACTIONS_PLUGIN_MODEL_FILE), build.data);
await fs.writeFile(
  path.join(outputDir, ACTIONS_PLUGIN_INFO_FILE),
  JSON.stringify(
    { pluginId: build.pluginId, hash: build.hash, actions },
    null,
    2
  ) + '\n'
);

console.log(
  `Built ${build.pluginId} (${build.hash.slice(0, 12)}) into ${outputDir}`
);
