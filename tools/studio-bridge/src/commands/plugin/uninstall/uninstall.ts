/**
 * `plugin uninstall` — remove the persistent Studio Bridge plugin.
 */

import { defineCommand } from '../../framework/define-command.js';
import { arg } from '../../framework/arg-builder.js';
import {
  uninstallManagedPluginAsync,
  type ManagedUninstallResult,
  assertNotManagedOnly,
} from '../managed-plugins.js';
import {
  getPersistentPluginPath,
  isPersistentPluginInstalled,
} from '../../../plugin/plugin-discovery.js';
import { uninstallPersistentPluginAsync } from '../../../plugin/persistent-plugin-installer.js';

export interface UninstallPluginResult {
  summary: string;
}

export async function uninstallPluginHandlerAsync(): Promise<UninstallPluginResult> {
  const pluginPath = getPersistentPluginPath();

  // Check first for a clean UX message, but rely on uninstallPersistentPluginAsync's
  // ENOENT handling for the authoritative outcome (avoids TOCTOU between this
  // check and the actual unlink).
  if (!isPersistentPluginInstalled()) {
    return {
      summary: 'Persistent plugin is not installed. Nothing to remove.',
    };
  }

  try {
    await uninstallPersistentPluginAsync();
  } catch (err) {
    if (
      err instanceof Error &&
      err.message.startsWith('Persistent plugin is not installed')
    ) {
      return { summary: err.message };
    }
    throw err;
  }

  return {
    summary: `Persistent plugin removed from ${pluginPath}`,
  };
}

interface UninstallArgs {
  path?: string;
  managed?: boolean;
}

export const uninstallCommand = defineCommand<
  UninstallArgs,
  UninstallPluginResult | ManagedUninstallResult
>({
  group: 'plugin',
  name: 'uninstall',
  description:
    'Remove the persistent Studio Bridge plugin. With --managed, unload a managed plugin from one Studio instead',
  category: 'infrastructure',
  safety: 'none',
  scope: 'session',
  args: {
    path: arg.positional({
      description:
        "With --managed, the project folder, or the plugin's id from 'plugin list' (default: the current folder)",
      required: false,
    }),
    managed: arg.flag({
      description: 'Unload a managed plugin from a Studio',
    }),
  },
  standalone: {
    when: (args) => !args.managed,
    handler: async (args, targeting) => {
      assertNotManagedOnly(
        args.path,
        targeting,
        'Add --managed to unload a managed plugin.'
      );
      return uninstallPluginHandlerAsync();
    },
  },
  handler: (session, args) =>
    uninstallManagedPluginAsync(session, args.path ?? process.cwd()),
});
