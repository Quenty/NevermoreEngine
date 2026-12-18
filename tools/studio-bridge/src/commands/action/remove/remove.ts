/**
 * `action remove` — take a file `action run -f` added out of its plugin,
 * which fires its `plugin.Unloading` so its actions go.
 */

import { defineCommand } from '../../framework/define-command.js';
import { arg } from '../../framework/arg-builder.js';
import type { BridgeSession } from '../../../bridge/index.js';
import { invalidInput } from '../../../messages/studio-bridge-error.js';
import {
  assertEditSession,
  resolvePluginReferenceAsync,
} from '../../plugin/managed-plugins.js';
import { scriptNameOf } from '../plugin-actions.js';

export interface RemoveActionFileResult {
  pluginId: string;
  name: string;
  removed: boolean;
  summary: string;
}

export async function removeActionFileHandlerAsync(
  session: BridgeSession,
  options: { plugin?: string; file: string }
): Promise<RemoveActionFileResult> {
  assertEditSession(session);
  if (options.plugin === undefined) {
    throw invalidInput(
      'action remove needs --plugin, to say which plugin the file was added to.',
      'Pass --plugin with the project folder or plugin id, or --plugin with no value and the file path.'
    );
  }

  const { pluginId } = await resolvePluginReferenceAsync(
    options.plugin,
    options.file
  );
  const name = scriptNameOf(options.file);
  const { removed } = await session.removeScriptAsync(pluginId, name);

  return {
    pluginId,
    name,
    removed,
    summary: removed
      ? `Removed ${name} from ${pluginId}.`
      : `${pluginId} has no added file named ${name}. Nothing to remove.`,
  };
}

export const actionRemoveCommand = defineCommand<
  { plugin?: string; file: string },
  RemoveActionFileResult
>({
  group: 'action',
  name: 'remove',
  description:
    'Remove a file action run -f added to a managed plugin, with the actions it registered',
  category: 'execution',
  safety: 'mutate',
  scope: 'session',
  args: {
    file: arg.positional({
      description:
        "The file that was added, or its name as 'action list' shows it",
    }),
    plugin: arg.option({
      description:
        "The managed plugin: its project folder, its id from 'plugin list', or no value to find the project from the file",
    }),
  },
  handler: async (session, args) =>
    removeActionFileHandlerAsync(session, {
      plugin: args.plugin,
      file: args.file,
    }),
});
