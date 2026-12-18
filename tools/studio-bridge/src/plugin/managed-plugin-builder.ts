/**
 * Builds a Rojo project into a managed plugin: the `.rbxm` the studio-bridge
 * plugin's PluginHost installs, with its scripts changed to run the way
 * Studio runs an installed plugin's (`build-scripts/transform-managed-plugin.lua`).
 */

import { createHash } from 'crypto';
import * as fs from 'fs/promises';
import * as path from 'path';
import { BuildContext } from '@quenty/nevermore-template-helpers/build';
import { resolvePackagePath } from '@quenty/nevermore-template-helpers/resolve-template-path';
import { StudioBridgeError } from '../messages/studio-bridge-error.js';

export const MANAGED_PLUGIN_PROJECT_FILE = 'default.project.json';

const transformScriptPath = resolvePackagePath(
  import.meta.url,
  'build-scripts',
  'transform-managed-plugin.lua'
);

export interface ManagedPluginBuild {
  pluginId: string;
  /** SHA-256 of the transformed model, in hex. */
  hash: string;
  /** The transformed `.rbxm`. */
  data: Buffer;
}

export interface ManagedPluginBuildDeps {
  createBuildContextAsync: () => Promise<
    Pick<
      BuildContext,
      | 'resolvePath'
      | 'rojoBuildAsync'
      | 'executeLuneTransformScriptAsync'
      | 'cleanupAsync'
    >
  >;
}

const defaultDeps: ManagedPluginBuildDeps = {
  createBuildContextAsync: () =>
    BuildContext.createAsync({ prefix: 'studio-bridge-managed-plugin-' }),
};

/**
 * The id a project installs under: its `package.json` name, or the folder's
 * name when it has none.
 */
export async function resolveManagedPluginIdAsync(
  projectDir: string
): Promise<string> {
  try {
    const packageJson = JSON.parse(
      await fs.readFile(path.join(projectDir, 'package.json'), 'utf-8')
    );
    if (typeof packageJson.name === 'string' && packageJson.name !== '') {
      return packageJson.name;
    }
  } catch {
    // No readable package.json: fall back to the folder name
  }
  return path.basename(path.resolve(projectDir));
}

export async function buildManagedPluginAsync(
  projectDir: string,
  overrides: Partial<ManagedPluginBuildDeps> = {}
): Promise<ManagedPluginBuild> {
  const deps = { ...defaultDeps, ...overrides };
  const resolvedDir = path.resolve(projectDir);
  const projectPath = path.join(resolvedDir, MANAGED_PLUGIN_PROJECT_FILE);

  try {
    await fs.access(projectPath);
  } catch {
    throw new StudioBridgeError({
      code: 'MANAGED_PLUGIN_NOT_FOUND',
      message: `${projectDir} has no ${MANAGED_PLUGIN_PROJECT_FILE}, so it can't be built as a plugin.`,
      fix: 'Pass the folder of a Rojo project.',
    });
  }

  const pluginId = await resolveManagedPluginIdAsync(resolvedDir);
  const buildContext = await deps.createBuildContextAsync();
  try {
    const builtPath = buildContext.resolvePath('built.rbxm');
    const transformedPath = buildContext.resolvePath('managed.rbxm');

    try {
      await buildContext.rojoBuildAsync({
        projectPath,
        output: builtPath,
        cwd: resolvedDir,
      });
    } catch (err) {
      throw new StudioBridgeError({
        code: 'MANAGED_PLUGIN_BUILD_FAILED',
        message: `Rojo couldn't build ${pluginId}.`,
        fix: `Run 'rojo build' in ${projectDir} to see why, and fix the project.`,
        cause: err,
      });
    }

    try {
      await buildContext.executeLuneTransformScriptAsync(
        transformScriptPath,
        builtPath,
        transformedPath
      );
    } catch (err) {
      throw new StudioBridgeError({
        code: 'MANAGED_PLUGIN_BUILD_FAILED',
        message: `Couldn't prepare ${pluginId}'s scripts to run as a plugin.`,
        fix: "Check that Lune is installed with 'aftman install', then run the command again with --verbose.",
        cause: err,
      });
    }

    const data = await fs.readFile(transformedPath);
    return {
      pluginId,
      hash: createHash('sha256').update(data).digest('hex'),
      data,
    };
  } finally {
    await buildContext.cleanupAsync();
  }
}
