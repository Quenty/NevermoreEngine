/**
 * `action list` — the actions each managed plugin registered, and the files
 * `action run -f` added.
 */

import {
  formatCount,
  formatTable,
  type TableColumn,
} from '@quenty/cli-output-helpers/reporting';
import { defineCommand } from '../../framework/define-command.js';
import { arg } from '../../framework/arg-builder.js';
import type { BridgeSession } from '../../../bridge/index.js';
import {
  assertEditSession,
  resolvePluginReferenceAsync,
} from '../../plugin/managed-plugins.js';
import { isAction } from '../plugin-actions.js';

export interface ActionInfo {
  pluginId: string;
  name: string;
  description: string;
  args: ActionArgumentInfo[];
}

export interface ActionArgumentInfo {
  name: string;
  type: string;
  description: string;
  optional: boolean;
}

export interface ActionFileInfo {
  pluginId: string;
  name: string;
  hash: string;
}

export interface ListActionsResult {
  placeName: string;
  actions: ActionInfo[];
  files: ActionFileInfo[];
  summary: string;
}

export async function listActionsHandlerAsync(
  session: BridgeSession,
  options: { plugin?: string } = {}
): Promise<ListActionsResult> {
  assertEditSession(session);

  const pluginId =
    options.plugin !== undefined
      ? (await resolvePluginReferenceAsync(options.plugin)).pluginId
      : undefined;
  const plugins = (await session.listPluginsAsync()).filter(
    (plugin) => pluginId === undefined || plugin.pluginId === pluginId
  );

  const actions = plugins.flatMap((plugin) =>
    plugin.definitions.filter(isAction).map((definition) => ({
      pluginId: plugin.pluginId,
      name: definition.Name,
      description: definition.Description,
      args: definition.Args.map((arg) => ({
        name: arg.Name,
        type: arg.Type,
        description: arg.Description,
        optional: arg.Optional === true,
      })),
    }))
  );
  const files = plugins.flatMap((plugin) =>
    plugin.scripts.map((script) => ({
      pluginId: plugin.pluginId,
      name: script.name,
      hash: script.hash,
    }))
  );
  const placeName = session.info.placeName;

  return {
    placeName,
    actions,
    files,
    summary: `${formatCount(
      actions.length,
      'action',
      'actions'
    )} and ${formatCount(
      files.length,
      'added file',
      'added files'
    )} in ${placeName}`,
  };
}

const actionColumns: TableColumn<ActionInfo>[] = [
  { header: 'Plugin', value: (action) => action.pluginId },
  { header: 'Action', value: (action) => action.name },
  { header: 'Args', value: (action) => formatArgs(action.args) },
  { header: 'Description', value: (action) => action.description },
];

/** Cmdr's usage form: `<name: type>`, or `[name: type]` when optional. */
function formatArgs(args: ActionArgumentInfo[]): string {
  return args
    .map((arg) =>
      arg.optional ? `[${arg.name}: ${arg.type}]` : `<${arg.name}: ${arg.type}>`
    )
    .join(' ');
}

const fileColumns: TableColumn<ActionFileInfo>[] = [
  { header: 'Plugin', value: (file) => file.pluginId },
  { header: 'Added file', value: (file) => file.name },
];

export const actionListCommand = defineCommand<
  { plugin?: string },
  ListActionsResult
>({
  group: 'action',
  name: 'list',
  description:
    'List the actions managed plugins registered, and the files action run -f added',
  category: 'execution',
  safety: 'read',
  scope: 'session',
  args: {
    plugin: arg.option({
      description:
        "Only this managed plugin: its project folder or its id from 'plugin list'",
    }),
  },
  cli: {
    body: (result) =>
      [
        formatTable(result.actions, actionColumns),
        ...(result.files.length > 0
          ? ['', formatTable(result.files, fileColumns)]
          : []),
      ].join('\n'),
    rows: (result) => ({
      columns: ['pluginId', 'name', 'description'],
      rows: result.actions.map((action) => [
        action.pluginId,
        action.name,
        action.description,
      ]),
    }),
  },
  handler: async (session, args) =>
    listActionsHandlerAsync(session, { plugin: args.plugin }),
});
