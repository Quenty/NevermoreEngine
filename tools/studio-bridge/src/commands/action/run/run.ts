/**
 * `action run` — call an action a managed plugin registered, optionally
 * adding the file that registers it first.
 */

import { defineCommand } from '../../framework/define-command.js';
import { arg } from '../../framework/arg-builder.js';
import type { BridgeSession } from '../../../bridge/index.js';
import type { SerializedReturnValue } from '../../../server/web-socket-protocol.js';
import { StudioBridgeError } from '../../../messages/studio-bridge-error.js';
import {
  formatReturnValues,
  INPUT_ARG_DESCRIPTION,
  readInputFilesAsync,
} from '../../console/exec/exec.js';
import { assertEditSession } from '../../plugin/managed-plugins.js';
import {
  addActionFileAsync,
  findAction,
  readActionReply,
  resolveActionPluginAsync,
  type AddedFile,
} from '../plugin-actions.js';

const DEFAULT_ACTION_TIMEOUT_MS = 120_000;

export interface RunActionOptions {
  name: string;
  plugin?: string;
  file?: string;
  args?: string[];
  inputs?: Buffer[];
  timeoutMs?: number;
}

export interface RunActionResult {
  pluginId: string;
  name: string;
  returnValues: SerializedReturnValue[];
  /** The file `-f` added, and whether it was new, changed or the same. */
  file?: AddedFile;
  summary: string;
}

export async function runActionHandlerAsync(
  session: BridgeSession,
  options: RunActionOptions
): Promise<RunActionResult> {
  assertEditSession(session);

  const { pluginId, parentPath } = await resolveActionPluginAsync(session, {
    plugin: options.plugin,
    file: options.file,
    actionName: options.name,
  });
  const file = options.file
    ? await addActionFileAsync(session, pluginId, options.file, parentPath)
    : undefined;

  const plugin = (await session.listPluginsAsync()).find(
    (info) => info.pluginId === pluginId
  );
  if (!plugin || !findAction(plugin, options.name)) {
    throw new StudioBridgeError({
      code: 'ACTION_NOT_FOUND',
      message: `${pluginId} has no action named ${options.name}.`,
      fix: options.file
        ? `Check that ${options.file} registers ${options.name} with StudioBridgeRegistry's RegisterAction.`
        : 'Pass -f with the file that registers it.',
    });
  }

  const reply = await session.invokePluginActionAsync(
    pluginId,
    options.name,
    {
      ...(options.args?.length ? { args: options.args } : {}),
      ...(options.inputs?.length
        ? { inputs: options.inputs.map((input) => input.toString('base64')) }
        : {}),
    },
    options.timeoutMs ?? DEFAULT_ACTION_TIMEOUT_MS
  );
  const returnValues = readActionReply(pluginId, options.name, reply);

  return {
    pluginId,
    name: options.name,
    returnValues,
    ...(file ? { file } : {}),
    summary: formatRunSummary(pluginId, options.name, file),
  };
}

function formatRunSummary(
  pluginId: string,
  name: string,
  file: AddedFile | undefined
): string {
  const ran = `Ran ${name} in ${pluginId}.`;
  switch (file?.status) {
    case 'added':
      return `Added ${file.name} to ${pluginId}. ${ran}`;
    case 'replaced':
      return `Replaced ${file.name} in ${pluginId} with the changed file. ${ran}`;
    default:
      return ran;
  }
}

interface ActionRunArgs {
  name: string;
  plugin?: string;
  file?: string;
  input?: string[];
  actionTimeout?: number;
  scriptArgs?: string[];
}

export const actionRunCommand = defineCommand<ActionRunArgs, RunActionResult>({
  group: 'action',
  name: 'run',
  description:
    'Call an action a managed plugin registered, adding the file that registers it first with -f',
  category: 'execution',
  safety: 'mutate',
  scope: 'session',
  args: {
    name: arg.positional({
      description: 'The name the action was registered under',
    }),
    plugin: arg.option({
      description:
        "The managed plugin: a Rojo project folder (installed, or reloaded if its build changed), an installed plugin's id, or no value to find the project from --file. Default: the project of --file, else the one plugin with the action",
    }),
    file: arg.option({
      description:
        'A Luau file that registers actions, added to the plugin first. It runs once and stays until a changed file with its name replaces it, the plugin unloads, or action remove',
      alias: 'f',
    }),
    input: arg.option({
      description: INPUT_ARG_DESCRIPTION,
      array: true,
    }),
    actionTimeout: arg.option({
      description: `Stop waiting for the action after this many milliseconds (default: ${DEFAULT_ACTION_TIMEOUT_MS})`,
      type: 'number',
    }),
    scriptArgs: arg.passthrough({
      description:
        'Arguments after --, passed to the action after its context (all strings)',
    }),
  },
  cli: {
    body: (result) => formatReturnValues(result.returnValues),
    output: 'data',
  },
  handler: async (session, args) =>
    runActionHandlerAsync(session, {
      name: args.name,
      plugin: args.plugin,
      file: args.file,
      args: args.scriptArgs,
      inputs: await readInputFilesAsync(args.input),
      timeoutMs: args.actionTimeout,
    }),
});
