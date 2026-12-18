/**
 * `console exec` — execute Luau code in a connected Studio session.
 *
 * Accepts inline code (positional), a file path (`--file`), or stdin.
 * This unifies the old `exec` and `run` commands.
 */

import * as fs from 'fs/promises';
import * as path from 'path';
import { OutputHelper } from '@quenty/cli-output-helpers';
import { defineCommand } from '../../framework/define-command.js';
import { arg } from '../../framework/arg-builder.js';
import { resolveScriptContentAsync } from '../../../cli/resolve-script-content.js';
import type { BridgeConnection, BridgeSession } from '../../../bridge/index.js';
import type { RunAs } from '../../../bridge/types.js';
import { tryExecuteLuauAsync } from '../../../roblox-mcp/index.js';
import { resolveStudioMcpTargetAsync } from '../../shared/studio-mcp-target.js';
import type { SerializedReturnValue } from '../../../server/web-socket-protocol.js';
import { invalidInput } from '../../../messages/studio-bridge-error.js';
import {
  ensureManagedPluginAsync,
  findCodeParentAsync,
  resolvePluginReferenceAsync,
} from '../../plugin/managed-plugins.js';

export interface ExecOptions {
  scriptContent: string;
  timeout?: number;
  /** Passed to the script as `...`. */
  args?: string[];
  /** Passed to the script as buffers in `...`, before `args`. */
  inputs?: Buffer[];
  runAs?: RunAs;
  /** Run the code as one of this installed managed plugin's Scripts. */
  pluginId?: string;
  /** Where in that plugin's tree the Script goes; its root by default. */
  parentPath?: string[];
}

export interface ExecResult {
  success: boolean;
  output: string[];
  error?: string;
  traceback?: string;
  returnValues?: SerializedReturnValue[];
  ranAs?: RunAs;
  summary: string;
}

export interface RunOptions {
  scriptPath: string;
  timeout?: number;
}

export interface RunResult {
  success: boolean;
  output: string[];
  error?: string;
  traceback?: string;
  returnValues?: SerializedReturnValue[];
  summary: string;
}

interface ConsoleExecArgs {
  code?: string;
  file?: string;
  scriptTimeout?: number;
  scriptArgs?: string[];
  input?: string[];
  runAs?: RunAs;
  plugin?: string;
}

/**
 * Execute inline Luau code in a connected Studio session.
 */
export async function execHandlerAsync(
  session: BridgeSession,
  options: ExecOptions,
  connection?: BridgeConnection
): Promise<ExecResult> {
  if (options.runAs === 'mcp') {
    return execThroughMcpAsync(session, options, connection);
  }
  const result = options.pluginId
    ? await session.execAsync(
        options.scriptContent,
        options.timeout,
        options.args,
        options.inputs,
        options.runAs,
        options.pluginId,
        options.parentPath
      )
    : options.runAs
    ? await session.execAsync(
        options.scriptContent,
        options.timeout,
        options.args,
        options.inputs,
        options.runAs
      )
    : options.inputs?.length
    ? await session.execAsync(
        options.scriptContent,
        options.timeout,
        options.args,
        options.inputs
      )
    : await session.execAsync(
        options.scriptContent,
        options.timeout,
        options.args
      );

  const output = (result.output ?? []).map((entry) =>
    typeof entry === 'string' ? entry : entry.body
  );

  return {
    success: result.success,
    output,
    error: result.error,
    traceback: result.traceback,
    returnValues: result.returnValues,
    ...(result.ranAs ? { ranAs: result.ranAs } : {}),
    summary: result.success ? 'Script executed successfully' : 'Script failed.',
  };
}

export const INPUT_ARG_DESCRIPTION =
  'File to send with the script, which receives it as a buffer in ... before any args. Repeat for more files';

export async function readInputFilesAsync(
  files: string[] | undefined
): Promise<Buffer[]> {
  return Promise.all(
    (files ?? []).map(async (file) => {
      try {
        return await fs.readFile(path.resolve(file));
      } catch {
        throw invalidInput(
          `Can't read the --input file '${file}'.`,
          'Check the path, then run the command again.'
        );
      }
    })
  );
}

async function execThroughMcpAsync(
  session: BridgeSession,
  options: ExecOptions,
  connection?: BridgeConnection
): Promise<ExecResult> {
  if (options.args?.length || options.inputs?.length) {
    throw invalidInput(
      "--run-as mcp can't pass args or --input, since Studio's MCP server only takes the code.",
      'Drop the args and --input, or use another --run-as.'
    );
  }
  const result = await tryExecuteLuauAsync(options.scriptContent, {
    ...(await resolveStudioMcpTargetAsync(session, connection)),
    context: session.info.context,
    ...(options.timeout !== undefined ? { timeoutMs: options.timeout } : {}),
  });
  return result.success
    ? {
        success: true,
        output: [],
        returnValues: [result.value],
        ranAs: 'mcp',
        summary: 'Script executed successfully',
      }
    : {
        success: false,
        output: [],
        error: attributeToStudioMcp(result.message),
        ranAs: 'mcp',
        summary: 'Script failed.',
      };
}

function attributeToStudioMcp(message: string): string {
  const source = "Studio's MCP server";
  return message.startsWith(source) ? message : `${source}: ${message}`;
}

/**
 * Read a Luau script file and execute it in a connected Studio session.
 */
export async function runHandlerAsync(
  session: BridgeSession,
  options: RunOptions
): Promise<RunResult> {
  const scriptContent = await fs.readFile(options.scriptPath, 'utf-8');
  const result = await session.execAsync(scriptContent, options.timeout);

  const output = (result.output ?? []).map((entry) =>
    typeof entry === 'string' ? entry : entry.body
  );

  return {
    success: result.success,
    output,
    error: result.error,
    traceback: result.traceback,
    returnValues: result.returnValues,
    summary: result.success
      ? `Script ${options.scriptPath} executed successfully`
      : `Script ${options.scriptPath} failed.`,
  };
}

export function formatReturnValues(
  returnValues: SerializedReturnValue[]
): string {
  return returnValues
    .map((value) => {
      if (typeof value === 'string') return value;
      if (
        typeof value === 'object' &&
        value !== null &&
        !Array.isArray(value) &&
        value.type === 'Nil'
      ) {
        return 'nil';
      }
      return JSON.stringify(value);
    })
    .join('\t');
}

/** Render an exec result as its output, then its return values, then its error. */
export function formatExecText(result: {
  output: string[];
  returnValues?: SerializedReturnValue[];
  error?: string;
  traceback?: string;
  ranAs?: RunAs;
}): string {
  const lines = [...result.output];
  if (result.returnValues && result.returnValues.length > 0) {
    lines.push(formatReturnValues(result.returnValues));
  }
  if (result.error) lines.push(result.error);
  if (result.traceback)
    lines.push(OutputHelper.formatDim(result.traceback.trimEnd()));
  if (result.ranAs && result.ranAs !== 'plugin') {
    lines.push(OutputHelper.formatDim(`(ran as ${result.ranAs})`));
  }
  return lines.join('\n');
}

export const execCommand = defineCommand<ConsoleExecArgs, ExecResult>({
  group: 'console',
  name: 'exec',
  description: 'Execute Luau code in a connected Studio session',
  category: 'execution',
  safety: 'mutate',
  changesDataModel: true,
  scope: 'session',
  args: {
    code: arg.positional({
      description: 'Inline Luau code to execute',
      required: false,
    }),
    file: arg.option({
      description: 'Path to a Luau script file to execute',
      alias: 'f',
    }),
    scriptTimeout: arg.option({
      description: 'Cancel the script after this many milliseconds',
      type: 'number',
    }),
    input: arg.option({
      description: INPUT_ARG_DESCRIPTION,
      array: true,
    }),
    runAs: arg.option({
      description:
        "Where the code runs: plugin (our plugin, its own copy of modules), game (an ordinary script in a running playtest, so require returns the game's modules) or mcp (Studio's MCP sandbox). Default: plugin where there is one, else game",
      choices: ['plugin', 'game', 'mcp'],
    }),
    plugin: arg.option({
      description:
        "Run the code as one of a managed plugin's Scripts, so require resolves through that plugin's loader: a Rojo project folder (installed, or reloaded if its build changed), an installed plugin's id, or no value to find the project from --file. Edit only",
    }),
    scriptArgs: arg.passthrough({
      description:
        'Arguments after --, passed to the script as ... (all strings)',
    }),
  },
  cli: {
    body: formatExecText,
    output: 'data',
  },
  handler: async (session, args, connection) => {
    const { scriptContent } = await resolveScriptContentAsync(args);
    const inputs = await readInputFilesAsync(args.input);

    if (args.plugin === undefined) {
      return execHandlerAsync(
        session,
        {
          scriptContent,
          timeout: args.scriptTimeout,
          args: args.scriptArgs,
          inputs,
          runAs: args.runAs,
        },
        connection
      );
    }

    if (args.runAs) {
      throw invalidInput(
        '--plugin runs the code in a managed plugin, so it takes no --run-as.',
        'Drop --run-as, or drop --plugin.'
      );
    }
    const reference = await resolvePluginReferenceAsync(args.plugin, args.file);
    const { pluginId, install } = await ensureManagedPluginAsync(
      session,
      reference
    );
    const result = await execHandlerAsync(session, {
      scriptContent,
      timeout: args.scriptTimeout,
      args: args.scriptArgs,
      inputs,
      pluginId,
      parentPath: await findCodeParentAsync(reference, args.file),
    });
    return install && install.status !== 'unchanged'
      ? { ...result, summary: `${install.summary} ${result.summary}` }
      : result;
  },
});
