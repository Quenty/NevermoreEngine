/**
 * studio-bridge's own actions, which run in Studio as a managed plugin
 * (`plugins/studio-bridge-actions-plugin`). `npm run build` builds it into
 * `dist/actions-plugin`, and the CLI installs it into each Edit session the
 * first time it runs an action there, skipping the install when the session
 * already runs the same build. A playtest gets it planted from Edit.
 */

import * as fs from 'fs/promises';
import * as path from 'path';
import { resolvePackagePath } from '@quenty/nevermore-template-helpers/resolve-template-path';
import { OutputHelper } from '@quenty/cli-output-helpers';
import { StudioBridgeError } from '../messages/studio-bridge-error.js';
import { warnUser } from '../messages/warn-user.js';
import { getStateDir } from '../state-dir.js';
import type { ManagedPluginBuild } from './managed-plugin-builder.js';
import type { ActionManifest } from './actions-plugin-manifest.js';
import type {
  InstallPluginResultMessage,
  ManagedPluginInfo,
  PluginContext,
} from '../server/web-socket-protocol.js';

/** The id studio-bridge's actions run under, beside any guest plugin. */
export const ACTIONS_PLUGIN_ID = '@quenty/studio-bridge-actions-plugin';

/** Where `npm run build` puts the built plugin, from the package root. */
export const ACTIONS_PLUGIN_BUILD_DIR = path.join('dist', 'actions-plugin');
export const ACTIONS_PLUGIN_MODEL_FILE = 'actions-plugin.rbxm';
export const ACTIONS_PLUGIN_INFO_FILE = 'actions-plugin.json';

/** What a session needs to answer for the actions plugin to be ensured. */
export interface ActionsPluginHost {
  listPluginsAsync(): Promise<ManagedPluginInfo[]>;
  installPluginAsync(
    pluginId: string,
    hash: string,
    data: Buffer
  ): Promise<InstallPluginResultMessage['payload']>;
}

/** The built actions plugin, with what each of its actions was built from. */
export interface ActionsPluginBuild extends ManagedPluginBuild {
  actions: ActionManifest;
}

let cachedBuild: Promise<ActionsPluginBuild> | undefined;

/** The built actions plugin this install of studio-bridge ships. */
export function loadActionsPluginBuildAsync(): Promise<ActionsPluginBuild> {
  cachedBuild ??= readActionsPluginBuildAsync().catch((err) => {
    cachedBuild = undefined;
    throw err;
  });
  return cachedBuild;
}

async function readActionsPluginBuildAsync(): Promise<ActionsPluginBuild> {
  const buildDir = resolvePackagePath(
    import.meta.url,
    ACTIONS_PLUGIN_BUILD_DIR
  );
  try {
    const info = JSON.parse(
      await fs.readFile(path.join(buildDir, ACTIONS_PLUGIN_INFO_FILE), 'utf-8')
    ) as { pluginId: string; hash: string; actions: ActionManifest };
    const data = await fs.readFile(
      path.join(buildDir, ACTIONS_PLUGIN_MODEL_FILE)
    );
    return {
      pluginId: info.pluginId,
      hash: info.hash,
      actions: info.actions,
      data,
    };
  } catch (err) {
    throw new StudioBridgeError({
      code: 'ACTIONS_PLUGIN_MISSING',
      message:
        'This studio-bridge install is missing the actions it runs in Studio.',
      fix: "Run 'npm install -g @quenty/studio-bridge' to reinstall it.",
      cause: err,
    });
  }
}

/**
 * The manifests of the builds Edit sessions ran, so a playtest planted from
 * one can later be checked action by action.
 */
export interface ActionManifestStore {
  readAsync(hash: string): Promise<ActionManifest | undefined>;
  writeAsync(hash: string, manifest: ActionManifest): Promise<void>;
}

const KEPT_MANIFESTS = 20;

export function createActionManifestFileStore(
  dir = path.join(getStateDir(), 'actions-plugin-builds')
): ActionManifestStore {
  const fileFor = (hash: string) => path.join(dir, `${hash}.json`);
  return {
    readAsync: async (hash) => {
      try {
        return JSON.parse(await fs.readFile(fileFor(hash), 'utf-8'));
      } catch {
        return undefined;
      }
    },
    writeAsync: async (hash, manifest) => {
      try {
        await fs.mkdir(dir, { recursive: true });
        await fs.writeFile(fileFor(hash), JSON.stringify(manifest));
        await pruneOldestAsync(dir, KEPT_MANIFESTS);
      } catch {}
    },
  };
}

async function pruneOldestAsync(dir: string, keep: number): Promise<void> {
  const files = await Promise.all(
    (
      await fs.readdir(dir)
    ).map(async (name) => {
      const file = path.join(dir, name);
      return { file, mtimeMs: (await fs.stat(file)).mtimeMs };
    })
  );
  files.sort((a, b) => b.mtimeMs - a.mtimeMs);
  await Promise.all(files.slice(keep).map(({ file }) => fs.rm(file)));
}

export interface ActionsPluginDeps {
  loadBuildAsync: () => Promise<ActionsPluginBuild>;
  manifests: ActionManifestStore;
}

const defaultDeps: ActionsPluginDeps = {
  loadBuildAsync: loadActionsPluginBuildAsync,
  manifests: createActionManifestFileStore(),
};

/**
 * Make sure `host` runs this build of the actions plugin, and return the hash
 * of the build it runs. An Edit session gets this build installed when it runs
 * another build or none. A playtest can't install one, so it runs what Edit
 * planted, which `warnIfActionOutdatedAsync` checks action by action.
 */
export async function ensureActionsPluginAsync(
  host: ActionsPluginHost,
  context: PluginContext,
  overrides: Partial<ActionsPluginDeps> = {}
): Promise<string | undefined> {
  const deps = { ...defaultDeps, ...overrides };
  const build = await deps.loadBuildAsync();
  const installed = (await host.listPluginsAsync()).find(
    (info) => info.pluginId === build.pluginId
  );
  if (context !== 'edit') {
    return installed?.hash;
  }

  // A playtest started from this session runs this build
  await deps.manifests.writeAsync(build.hash, build.actions);
  if (installed?.hash !== build.hash) {
    OutputHelper.verbose(
      `[actions] Installing ${build.pluginId} (${build.hash.slice(0, 12)})`
    );
    await host.installPluginAsync(build.pluginId, build.hash, build.data);
  }
  return build.hash;
}

/**
 * Warn when a playtest runs action `name` from another build than this CLI's
 * and the action changed between them. With no record of what the playtest's
 * build held, the action may have changed, so that warns too.
 */
export async function warnIfActionOutdatedAsync(
  name: string,
  runningHash: string | undefined,
  overrides: Partial<ActionsPluginDeps> = {}
): Promise<void> {
  const deps = { ...defaultDeps, ...overrides };
  const build = await deps.loadBuildAsync();
  if (runningHash === undefined || runningHash === build.hash) {
    return;
  }

  const current = build.actions[name];
  const running = (await deps.manifests.readAsync(runningHash))?.[name];
  if (current && running && current.hash === running.hash) {
    return;
  }

  warnUser({
    code: 'ACTION_OUTDATED',
    message: `This playtest runs an older '${
      current?.command ?? name
    }' than this CLI.`,
    fix: "Run 'studio-bridge playtest restart' to update it.",
    cause: `The playtest runs actions build ${runningHash.slice(
      0,
      6
    )}, this CLI has ${build.hash.slice(0, 6)}${
      running ? '' : "; no record of the playtest's build"
    }.`,
  });
}
