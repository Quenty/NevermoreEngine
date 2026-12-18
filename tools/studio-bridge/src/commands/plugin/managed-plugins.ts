/**
 * Managed plugins: Rojo projects the studio-bridge plugin's PluginHost runs
 * in an Edit session the way Studio runs an installed plugin, until it's
 * uninstalled or the session closes. See `docs/managed-plugins.md`.
 */

import * as fs from 'fs/promises';
import * as path from 'path';
import type { BridgeSession } from '../../bridge/index.js';
import {
  invalidInput,
  StudioBridgeError,
} from '../../messages/studio-bridge-error.js';
import type { SessionTargeting } from '../framework/define-command.js';
import {
  buildManagedPluginAsync,
  MANAGED_PLUGIN_PROJECT_FILE,
  resolveManagedPluginIdAsync,
  type ManagedPluginBuild,
} from '../../plugin/managed-plugin-builder.js';
import { ACTIONS_PLUGIN_ID } from '../../plugin/actions-plugin.js';
import {
  findInstancePath,
  readSourcemapAsync,
  type SourcemapNode,
} from '../../plugin/rojo-sourcemap.js';

export type ManagedInstallStatus = 'installed' | 'reloaded' | 'unchanged';

export interface ManagedInstallResult {
  pluginId: string;
  hash: string;
  placeName: string;
  status: ManagedInstallStatus;
  summary: string;
}

export interface ManagedUninstallResult {
  pluginId: string;
  placeName: string;
  uninstalled: boolean;
  summary: string;
}

/**
 * What `--plugin`, or `plugin uninstall`'s path, names: a Rojo project to
 * build, or the id of a plugin that's already installed.
 */
export type PluginReference =
  | { kind: 'project'; projectDir: string; pluginId: string }
  | { kind: 'id'; pluginId: string };

/** A managed plugin, installed or reloaded if it was named by its project. */
export interface ResolvedManagedPlugin {
  pluginId: string;
  /** Set when the plugin was named by its project, which was installed first. */
  install?: ManagedInstallResult;
}

export interface ManagedInstallDeps {
  buildAsync: (projectDir: string) => Promise<ManagedPluginBuild>;
}

const defaultInstallDeps: ManagedInstallDeps = {
  buildAsync: (projectDir) => buildManagedPluginAsync(projectDir),
};

/**
 * Build `projectDir` and install it into `session`, sending nothing when the
 * session already runs the same build.
 */
export async function installManagedPluginAsync(
  session: BridgeSession,
  projectDir: string,
  overrides: Partial<ManagedInstallDeps> = {}
): Promise<ManagedInstallResult> {
  const deps = { ...defaultInstallDeps, ...overrides };
  assertEditSession(session);

  const build = await deps.buildAsync(projectDir);
  const placeName = session.info.placeName;
  const installed = (await session.listPluginsAsync()).find(
    (info) => info.pluginId === build.pluginId
  );

  let status: ManagedInstallStatus;
  if (installed?.hash === build.hash) {
    status = 'unchanged';
  } else {
    const result = await session.installPluginAsync(
      build.pluginId,
      build.hash,
      build.data
    );
    status = result.skipped
      ? 'unchanged'
      : installed
      ? 'reloaded'
      : 'installed';
  }

  return {
    pluginId: build.pluginId,
    hash: build.hash,
    placeName,
    status,
    summary: formatInstallSummary(build.pluginId, placeName, status),
  };
}

/**
 * Resolve what `--plugin` names. A folder is a project. Anything else is a
 * plugin id. No value finds the project from `file`: the nearest folder
 * above it with a `default.project.json`.
 */
export async function resolvePluginReferenceAsync(
  value: string | undefined,
  file?: string
): Promise<PluginReference> {
  if (value) {
    if (await isDirectoryAsync(value)) {
      const projectDir = path.resolve(value);
      return {
        kind: 'project',
        projectDir,
        pluginId: await resolveManagedPluginIdAsync(projectDir),
      };
    }
    return { kind: 'id', pluginId: value };
  }

  if (!file) {
    throw invalidInput(
      '--plugin needs a project folder or a plugin id, or -f to find the project from.',
      'Pass --plugin <folder>, or pass -f with a file inside the project.'
    );
  }

  const projectDir = await findProjectDirAsync(file);
  return {
    kind: 'project',
    projectDir,
    pluginId: await resolveManagedPluginIdAsync(projectDir),
  };
}

/**
 * Make sure the plugin `reference` names runs in `session`, so code can run in
 * it: a project is installed, or reloaded if its build changed, and an id must
 * already be installed. studio-bridge's own actions take no code.
 */
export async function ensureManagedPluginAsync(
  session: BridgeSession,
  reference: PluginReference,
  overrides: Partial<ManagedInstallDeps> = {}
): Promise<ResolvedManagedPlugin> {
  assertEditSession(session);

  if (reference.pluginId === ACTIONS_PLUGIN_ID) {
    throw invalidInput(
      "studio-bridge's own actions don't take code from --plugin.",
      'Pass the folder or id of your own managed plugin.'
    );
  }

  if (reference.kind === 'project') {
    const install = await installManagedPluginAsync(
      session,
      reference.projectDir,
      overrides
    );
    return { pluginId: install.pluginId, install };
  }

  const installed = await session.listPluginsAsync();
  if (!installed.some((info) => info.pluginId === reference.pluginId)) {
    throw new StudioBridgeError({
      code: 'MANAGED_PLUGIN_NOT_INSTALLED',
      message: `${reference.pluginId} isn't installed in ${session.info.placeName}.`,
      fix: "Pass the plugin's project folder to --plugin to install it, or run 'studio-bridge plugin list' to see what is installed.",
    });
  }
  return { pluginId: reference.pluginId };
}

/**
 * Where code from `file` runs in the plugin `reference` names: as a sibling of
 * the instance its project builds `file` into, so its requires resolve as
 * they do for that module. `undefined`, the plugin's root, for a plugin id or
 * a file the project doesn't build.
 */
export async function findCodeParentAsync(
  reference: PluginReference,
  file: string | undefined,
  readSourcemap: (
    projectDir: string
  ) => Promise<SourcemapNode> = readSourcemapAsync
): Promise<string[] | undefined> {
  if (reference.kind !== 'project' || !file) {
    return undefined;
  }
  const instancePath = findInstancePath(
    await readSourcemap(reference.projectDir),
    reference.projectDir,
    file
  );
  return instancePath?.slice(0, -1);
}

/** The nearest folder at or above `file` with a `default.project.json`. */
export async function findProjectDirAsync(file: string): Promise<string> {
  const start = path.dirname(path.resolve(file));
  for (let dir = start; ; dir = path.dirname(dir)) {
    try {
      await fs.access(path.join(dir, MANAGED_PLUGIN_PROJECT_FILE));
      return dir;
    } catch {
      // Keep looking further up
    }
    if (path.dirname(dir) === dir) {
      break;
    }
  }
  throw new StudioBridgeError({
    code: 'MANAGED_PLUGIN_NOT_FOUND',
    message: `No folder above ${file} has a ${MANAGED_PLUGIN_PROJECT_FILE}, so there's no project to run it in.`,
    fix: 'Pass the project folder to --plugin.',
  });
}

/**
 * Unload a managed plugin from `session`. `pluginOrPath` is a project folder,
 * or the id `plugin list` shows.
 */
export async function uninstallManagedPluginAsync(
  session: BridgeSession,
  pluginOrPath: string
): Promise<ManagedUninstallResult> {
  assertEditSession(session);

  const { pluginId } = await resolvePluginReferenceAsync(pluginOrPath);
  const placeName = session.info.placeName;
  const { uninstalled } = await session.uninstallPluginAsync(pluginId);

  return {
    pluginId,
    placeName,
    uninstalled,
    summary: uninstalled
      ? `Uninstalled ${pluginId} from ${placeName}.`
      : `${pluginId} isn't installed in ${placeName}. Nothing to remove.`,
  };
}

/**
 * Refuses a path, --target or --context on the persistent plugin's
 * install and uninstall, which only a managed plugin uses.
 */
export function assertNotManagedOnly(
  path: string | undefined,
  targeting: SessionTargeting,
  fix: string
): void {
  if (
    path !== undefined ||
    targeting.target !== undefined ||
    targeting.context !== undefined
  ) {
    throw invalidInput(
      'A path, --target or --context only applies to a managed plugin.',
      fix
    );
  }
}

export function assertEditSession(session: BridgeSession): void {
  if (session.context !== 'edit') {
    throw new StudioBridgeError({
      code: 'MANAGED_PLUGIN_NEEDS_EDIT',
      message: `Managed plugins run in Edit, but this targets the ${session.context} session.`,
      fix: 'Target Edit with --context edit.',
    });
  }
}

async function isDirectoryAsync(value: string): Promise<boolean> {
  try {
    return (await fs.stat(value)).isDirectory();
  } catch {
    return false;
  }
}

function formatInstallSummary(
  pluginId: string,
  placeName: string,
  status: ManagedInstallStatus
): string {
  switch (status) {
    case 'installed':
      return `Installed ${pluginId} in ${placeName}.`;
    case 'reloaded':
      return `Reloaded ${pluginId} in ${placeName} with the new build.`;
    case 'unchanged':
      return `${pluginId} is already up to date in ${placeName}.`;
  }
}
