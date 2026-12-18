/**
 * Actions: what a managed plugin registers with `StudioBridgeRegistry`'s
 * `RegisterAction`, which `action run` calls. A file added with
 * `action run -f` stays in the plugin as a Script named after the file, so a
 * changed file replaces it and `action remove` takes it out. See
 * `docs/managed-plugins.md`.
 */

import { createHash } from 'crypto';
import * as fs from 'fs/promises';
import * as path from 'path';
import type { BridgeSession } from '../../bridge/index.js';
import type {
  HandlerDefinition,
  ManagedPluginInfo,
  PluginMessage,
  SerializedReturnValue,
} from '../../server/web-socket-protocol.js';
import {
  invalidInput,
  StudioBridgeError,
} from '../../messages/studio-bridge-error.js';
import {
  ensureManagedPluginAsync,
  findCodeParentAsync,
  resolvePluginReferenceAsync,
  type ManagedInstallDeps,
} from '../plugin/managed-plugins.js';

/** The message an action's result comes back as, whatever its name. */
export const ACTION_RESPONSE_TYPE = 'actionResult';

const SCRIPT_EXTENSIONS = ['.lua', '.luau'];

export type AddedFileStatus = 'added' | 'replaced' | 'unchanged';

export interface AddedFile {
  name: string;
  status: AddedFileStatus;
}

/** Whether a plugin registered `definition` as an action, not a raw handler. */
export function isAction(definition: HandlerDefinition): boolean {
  return definition.ResponseType === ACTION_RESPONSE_TYPE;
}

/** The name a file is added under: its file name without the extension. */
export function scriptNameOf(fileOrName: string): string {
  const base = path.basename(fileOrName);
  const extension = path.extname(base);
  return SCRIPT_EXTENSIONS.includes(extension)
    ? base.slice(0, -extension.length)
    : base;
}

export interface ResolvedActionPlugin {
  pluginId: string;
  /** Where `-f` goes in the plugin's tree; its root when undefined. */
  parentPath?: string[];
}

/**
 * The plugin `--plugin` names, installed or reloaded if it names a project.
 * Without `--plugin`, `-f` names the project, and without either the plugin
 * is the one installed plugin that registered `actionName`.
 */
export async function resolveActionPluginAsync(
  session: BridgeSession,
  options: { plugin?: string; file?: string; actionName: string },
  overrides: Partial<ManagedInstallDeps> = {},
  findCodeParent: typeof findCodeParentAsync = findCodeParentAsync
): Promise<ResolvedActionPlugin> {
  if (options.plugin !== undefined || options.file !== undefined) {
    const reference = await resolvePluginReferenceAsync(
      options.plugin,
      options.file
    );
    const { pluginId } = await ensureManagedPluginAsync(
      session,
      reference,
      overrides
    );
    return {
      pluginId,
      parentPath: await findCodeParent(reference, options.file),
    };
  }

  const plugins = await session.listPluginsAsync();
  const owners = plugins.filter((plugin) =>
    findAction(plugin, options.actionName)
  );
  if (owners.length === 1) {
    return { pluginId: owners[0].pluginId };
  }
  if (owners.length === 0) {
    throw new StudioBridgeError({
      code: 'ACTION_NOT_FOUND',
      message: `No managed plugin in ${session.info.placeName} has an action named ${options.actionName}.`,
      fix: 'Pass -f with the file that registers it, and --plugin with its project.',
    });
  }
  throw invalidInput(
    `Several managed plugins have an action named ${
      options.actionName
    }: ${owners.map((plugin) => plugin.pluginId).join(', ')}.`,
    'Pass --plugin to pick one.'
  );
}

/**
 * Add `file` to the plugin as a lasting Script, unless the same file is
 * already there. A changed file replaces the one with its name.
 */
export async function addActionFileAsync(
  session: BridgeSession,
  pluginId: string,
  file: string,
  parentPath?: string[]
): Promise<AddedFile> {
  const source = await readFileAsync(file);
  const name = scriptNameOf(file);
  const hash = createHash('sha256')
    .update(source)
    .update(JSON.stringify(parentPath ?? []))
    .digest('hex');

  const plugin = (await session.listPluginsAsync()).find(
    (info) => info.pluginId === pluginId
  );
  const existing = plugin?.scripts.find((script) => script.name === name);
  if (existing?.hash === hash) {
    return { name, status: 'unchanged' };
  }

  const result = await session.installScriptAsync(
    pluginId,
    name,
    hash,
    source,
    parentPath
  );
  return {
    name,
    status: result.skipped ? 'unchanged' : existing ? 'replaced' : 'added',
  };
}

/** The definition of the action `name` that `plugin` registered. */
export function findAction(
  plugin: ManagedPluginInfo,
  name: string
): HandlerDefinition | undefined {
  return plugin.definitions.find(
    (definition) => definition.Name === name && isAction(definition)
  );
}

/** An action's return values, or the failure its reply carries. */
export function readActionReply(
  pluginId: string,
  name: string,
  reply: PluginMessage
): SerializedReturnValue[] {
  if (reply.type === ACTION_RESPONSE_TYPE) {
    return reply.payload.returnValues;
  }
  if (reply.type === 'error') {
    if (reply.payload.code === 'UNKNOWN_PLUGIN') {
      throw new StudioBridgeError({
        code: 'MANAGED_PLUGIN_NOT_INSTALLED',
        message: `${pluginId} stopped running before ${name} could run.`,
        fix: 'Run the command again with --plugin and the project folder.',
      });
    }
    throw new StudioBridgeError({
      code: 'ACTION_FAILED',
      message: `${name} in ${pluginId} failed: ${reply.payload.message}`,
    });
  }
  throw new Error(
    `Expected '${ACTION_RESPONSE_TYPE}' from ${pluginId}'s ${name}, got '${reply.type}'`
  );
}

async function readFileAsync(file: string): Promise<string> {
  try {
    return await fs.readFile(path.resolve(file), 'utf-8');
  } catch (cause) {
    throw new StudioBridgeError({
      code: 'INVALID_INPUT',
      message: `Can't read --file '${file}'.`,
      fix: 'Check the path, then run the command again.',
      cause,
    });
  }
}
