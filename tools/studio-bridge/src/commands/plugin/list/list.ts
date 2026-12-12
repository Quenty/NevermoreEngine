/**
 * `plugin list` — the managed plugins a Studio runs, and the actions each
 * registered.
 */

import {
  formatCount,
  formatTable,
  type TableColumn,
} from '@quenty/cli-output-helpers/reporting';
import { defineCommand } from '../../framework/define-command.js';
import type { BridgeSession } from '../../../bridge/index.js';
import type { ManagedPluginInfo } from '../../../server/web-socket-protocol.js';
import { StudioBridgeError } from '../../../messages/studio-bridge-error.js';

const SHORT_HASH_LENGTH = 12;

export interface ListPluginsResult {
  placeName: string;
  plugins: ManagedPluginInfo[];
  summary: string;
}

export async function listPluginsHandlerAsync(
  session: BridgeSession
): Promise<ListPluginsResult> {
  if (session.context !== 'edit') {
    throw new StudioBridgeError({
      code: 'MANAGED_PLUGIN_NEEDS_EDIT',
      message: `Managed plugins run in Edit, but this targets the ${session.context} session.`,
      fix: 'Target Edit with --context edit.',
    });
  }

  const plugins = await session.listPluginsAsync();
  const placeName = session.info.placeName;

  return {
    placeName,
    plugins,
    summary: `${formatCount(
      plugins.length,
      'managed plugin',
      'managed plugins'
    )} in ${placeName}`,
  };
}

const pluginColumns: TableColumn<ManagedPluginInfo>[] = [
  { header: 'Plugin', value: (plugin) => plugin.pluginId },
  {
    header: 'Hash',
    value: (plugin) => plugin.hash.slice(0, SHORT_HASH_LENGTH),
  },
  {
    header: 'Actions',
    value: (plugin) =>
      plugin.definitions.map((definition) => definition.Name).join(', '),
  },
];

export const pluginListCommand = defineCommand<
  Record<string, never>,
  ListPluginsResult
>({
  group: 'plugin',
  name: 'list',
  description:
    'List the managed plugins a Studio runs, and the actions they registered',
  category: 'infrastructure',
  safety: 'read',
  scope: 'session',
  args: {},
  cli: {
    body: (result) => formatTable(result.plugins, pluginColumns),
    rows: (result) => ({
      columns: ['pluginId', 'hash', 'actions'],
      rows: result.plugins.map((plugin) => [
        plugin.pluginId,
        plugin.hash,
        plugin.definitions.map((definition) => definition.Name).join(' '),
      ]),
    }),
  },
  handler: async (session) => listPluginsHandlerAsync(session),
});
