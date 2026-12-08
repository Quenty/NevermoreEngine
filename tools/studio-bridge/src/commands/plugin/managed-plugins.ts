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
  resolveManagedPluginIdAsync,
  type ManagedPluginBuild,
} from '../../plugin/managed-plugin-builder.js';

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
 * Unload a managed plugin from `session`. `pluginOrPath` is a project folder,
 * or the id `plugin list` shows.
 */
export async function uninstallManagedPluginAsync(
  session: BridgeSession,
  pluginOrPath: string
): Promise<ManagedUninstallResult> {
  assertEditSession(session);

  const pluginId = await resolvePluginIdAsync(pluginOrPath);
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

function assertEditSession(session: BridgeSession): void {
  if (session.context !== 'edit') {
    throw new StudioBridgeError({
      code: 'MANAGED_PLUGIN_NEEDS_EDIT',
      message: `Managed plugins run in Edit, but this targets the ${session.context} session.`,
      fix: 'Target Edit with --context edit.',
    });
  }
}

async function resolvePluginIdAsync(pluginOrPath: string): Promise<string> {
  try {
    if ((await fs.stat(pluginOrPath)).isDirectory()) {
      return await resolveManagedPluginIdAsync(path.resolve(pluginOrPath));
    }
  } catch {
    // Not a folder, so it names the plugin
  }
  return pluginOrPath;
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
