/**
 * Public session handle that delegates to a TransportHandle. Provides
 * typed action methods for interacting with a connected Studio plugin.
 * Works identically whether backed by a direct WebSocket connection
 * (host) or a relayed connection through the host (client).
 *
 * Consumers get BridgeSession instances from BridgeConnection -- they
 * never construct them directly.
 */

import { randomUUID } from 'crypto';
import { EventEmitter } from 'events';
import type { TransportHandle } from './internal/session-tracker.js';
import type {
  SessionInfo,
  SessionContext,
  ExecResult,
  StateResult,
  ScreenshotResult,
  LogsResult,
  ExportInstancesResult,
  ImportInstancesResult,
  LogOptions,
  PlaytestMode,
  PlaytestEndResult,
  EndPlaytestResult,
} from './types.js';
import { ActionTimeoutError, SessionDisconnectedError } from './types.js';
import { StudioBridgeError } from '../messages/studio-bridge-error.js';
import { RequestTimeoutError } from '../server/pending-request-map.js';
import type {
  PluginMessage,
  ServerMessage,
  OutputLevel,
  FindInstancesRequest,
  InspectInstanceRequest,
  InspectInstanceResultMessage,
  FindInstancesResultMessage,
  SampleInstancesRequest,
  SampleInstancesResultMessage,
  RecordViewportRequest,
  RecordViewportResultMessage,
  ViewportReadOptions,
  GrepScriptsRequest,
  GrepScriptsResultMessage,
  InstallPluginResultMessage,
  InstallScriptResultMessage,
  ManagedPluginInfo,
  RemoveScriptResultMessage,
  UninstallPluginResultMessage,
} from '../server/web-socket-protocol.js';
import {
  ACTIONS_PLUGIN_ID,
  ensureActionsPluginAsync,
  warnIfActionOutdatedAsync,
} from '../plugin/actions-plugin.js';
import { OutputHelper } from '@quenty/cli-output-helpers';
import {
  formatInstanceMatches,
  isInstanceMatchesDetails,
} from '../commands/shared/instance-tree.js';
import {
  MAX_EXECUTE_INPUT_BYTES,
  type PlaytestBridgePayload,
  type PlaytestPlayerPayload,
  type PlaytestPlayersRequest,
} from '../server/web-socket-protocol.js';

export interface PlaytestPlayersResult {
  players: PlaytestPlayerPayload[];
  remaining: string[];
}

const EXECUTE_REPLY_GRACE_MS = 5_000;

const DEFAULT_TIMEOUTS: Record<string, number> = {
  execute: 120_000,
  queryState: 5_000,
  captureScreenshot: 30_000,
  inspectInstance: 60_000,
  exportInstances: 60_000,
  importInstances: 60_000,
  installPlugin: 60_000,
  uninstallPlugin: 30_000,
  installScript: 30_000,
  removeScript: 10_000,
  listPlugins: 10_000,
  findInstances: 60_000,
  sampleInstances: 30_000,
  recordViewport: 120_000,
  grepScripts: 60_000,
  queryLogs: 10_000,
  endPlaytest: 5_000,
};

/** Map an `execute`-style reply onto an ExecResult. */
function toExecResult(result: PluginMessage): ExecResult {
  if (result.type === 'scriptComplete') {
    const output = (result.payload.output ?? []).map((entry) => ({
      level: entry.level as OutputLevel,
      body: entry.body,
    }));
    return {
      success: result.payload.success,
      output,
      error: result.payload.error,
      traceback: result.payload.traceback,
      returnValues: result.payload.returnValues,
      ...(result.payload.ranAs ? { ranAs: result.payload.ranAs } : {}),
    };
  }

  if (result.type === 'error') {
    return {
      success: false,
      output: [],
      error: result.payload?.message ?? 'Unknown plugin error',
    };
  }

  throw pluginError('scriptComplete', result);
}

const PLUGIN_INSTALL_FIX = "Run 'studio-bridge plugin install'.";

const BUG_ERROR_CODES = new Set(['INTERNAL_ERROR', 'UNKNOWN']);

export function pluginError(
  expectedType: string,
  result: PluginMessage,
  sessionId = result.sessionId
): Error {
  if (result.type !== 'error') {
    return new Error(
      `Expected '${expectedType}' response from plugin, got '${result.type}'`
    );
  }

  const code: string = result.payload?.code ?? 'UNKNOWN';
  const details = result.payload?.details;
  const message = isInstanceMatchesDetails(details)
    ? formatInstanceMatches(
        result.payload?.message ?? 'Several instances match',
        details
      )
    : result.payload?.message ?? 'Unknown plugin error';

  if (BUG_ERROR_CODES.has(code)) {
    return new Error(`Studio failed running '${expectedType}': ${message}`);
  }
  if (code === 'SESSION_MISMATCH') {
    return new SessionDisconnectedError(sessionId);
  }
  if (code === 'UNKNOWN_PLUGIN') {
    return new StudioBridgeError({
      code: 'ACTIONS_NOT_RUNNING',
      message: "studio-bridge's actions aren't running in this session.",
      fix: "Run the command again. In a playtest, restart it with 'studio-bridge playtest restart'.",
      cause: message,
    });
  }
  if (code === 'UNKNOWN_REQUEST') {
    return new StudioBridgeError({
      code: 'PLUGIN_OUTDATED',
      message:
        'The studio-bridge plugin in Studio is too old for this command.',
      fix: PLUGIN_INSTALL_FIX,
      cause: message,
    });
  }
  return new StudioBridgeError({ code, message: asSentence(message) });
}

function asSentence(message: string): string {
  const trimmed = message.trim();
  const [first, ...rest] = trimmed.split('\n');
  const sentence = /[.!?:]$/.test(first) ? first : `${first}.`;
  return [sentence, ...rest].join('\n');
}

export class BridgeSession extends EventEmitter {
  private _info: SessionInfo;
  private _handle: TransportHandle;
  private _actionsPluginReady: Promise<string | undefined> | undefined;
  private _ignoresOutdatedActions = false;

  constructor(info: SessionInfo, handle: TransportHandle) {
    super();
    this._info = info;
    this._handle = handle;

    this._handle.on('disconnected', () => {
      this.emit('disconnected');
    });

    this._handle.on('message', (msg: PluginMessage) => {
      if (msg.type === 'stateChange') {
        this._info = { ...this._info, state: msg.payload.newState };
        this.emit('state-changed', msg.payload.newState);
      }
    });
  }

  /** Read-only metadata about this session. */
  get info(): SessionInfo {
    return this._info;
  }

  /** Which Studio VM this session represents (edit, client, or server). */
  get context(): SessionContext {
    return this._info.context;
  }

  /** Whether the session's plugin is still connected. */
  get isConnected(): boolean {
    return this._handle.isConnected;
  }

  async execAsync(
    code: string,
    timeout?: number,
    args?: string[],
    inputs?: Buffer[],
    runAs?: 'plugin' | 'game',
    pluginId?: string,
    parentPath?: string[]
  ): Promise<ExecResult> {
    const inputBytes = (inputs ?? []).reduce((sum, b) => sum + b.length, 0);
    if (inputBytes > MAX_EXECUTE_INPUT_BYTES) {
      throw new StudioBridgeError({
        code: 'INVALID_INPUT',
        message: `The --input files add up to ${_formatMiB(
          inputBytes
        )}, over the ${_formatMiB(
          MAX_EXECUTE_INPUT_BYTES
        )} a script can be sent with.`,
        fix: 'Split the input across several runs.',
      });
    }

    // The plugin cancels the script at the timeout and replies, so wait a
    // little longer than that for the reply
    const timeoutMs = timeout ?? DEFAULT_TIMEOUTS.execute;
    const result = await this._invokeAsync(
      'execute',
      {
        script: code,
        timeoutMs,
        ...(args && args.length > 0 ? { args } : {}),
        ...(inputs && inputs.length > 0
          ? { inputs: inputs.map((input) => input.toString('base64')) }
          : {}),
        ...(runAs ? { runAs } : {}),
        ...(pluginId ? { pluginId } : {}),
        ...(parentPath ? { parentPath } : {}),
      },
      timeoutMs + EXECUTE_REPLY_GRACE_MS
    );

    return toExecResult(result);
  }

  async queryStateAsync(): Promise<StateResult> {
    const result = await this._invokeAsync(
      'queryState',
      {},
      DEFAULT_TIMEOUTS.queryState
    );

    if (result.type === 'stateResult') {
      return {
        state: result.payload.state,
        placeId: result.payload.placeId,
        placeName: result.payload.placeName,
        gameId: result.payload.gameId,
        viewportSize: result.payload.viewportSize,
        studioVersion: result.payload.studioVersion,
      };
    }

    throw pluginError('stateResult', result);
  }

  async captureScreenshotAsync(
    options: ViewportReadOptions = {}
  ): Promise<ScreenshotResult> {
    const result = await this._invokeAsync(
      'captureScreenshot',
      { format: 'png', ...options },
      DEFAULT_TIMEOUTS.captureScreenshot
    );

    if (result.type === 'screenshotResult') {
      return {
        data: result.payload.data,
        format: result.payload.format,
        width: result.payload.width,
        height: result.payload.height,
      };
    }

    throw pluginError('screenshotResult', result);
  }

  async queryLogsAsync(options?: LogOptions): Promise<LogsResult> {
    const result = await this._invokeAsync(
      'queryLogs',
      {
        count: options?.count,
        direction: options?.direction,
        levels: options?.levels,
        includeInternal: options?.includeInternal,
        ...(options?.since !== undefined ? { since: options.since } : {}),
        ...(options?.groupRepeats ? { groupRepeats: true } : {}),
      },
      DEFAULT_TIMEOUTS.queryLogs
    );

    if (result.type === 'logsResult') {
      return {
        entries: result.payload.entries,
        total: result.payload.total,
        bufferCapacity: result.payload.bufferCapacity,
      };
    }

    throw pluginError('logsResult', result);
  }

  async inspectInstanceAsync(
    options: InspectInstanceRequest
  ): Promise<InspectInstanceResultMessage['payload']> {
    const result = await this._invokeAsync(
      'inspectInstance',
      options,
      DEFAULT_TIMEOUTS.inspectInstance
    );

    if (result.type === 'inspectInstanceResult') {
      return result.payload;
    }

    throw pluginError('inspectInstanceResult', result);
  }

  /** Search the DataModel for instances by name, class and tag. */
  async findInstancesAsync(
    options: FindInstancesRequest
  ): Promise<FindInstancesResultMessage['payload']> {
    const result = await this._invokeAsync(
      'findInstances',
      options,
      DEFAULT_TIMEOUTS.findInstances
    );

    if (result.type === 'findInstancesResult') {
      return result.payload;
    }

    throw pluginError('findInstancesResult', result);
  }

  async sampleInstancesAsync(
    options: SampleInstancesRequest
  ): Promise<SampleInstancesResultMessage['payload']> {
    const result = await this._invokeAsync(
      'sampleInstances',
      options,
      Math.ceil(
        (options.watch ? options.watch.wait ?? 0 : options.duration ?? 0) * 1000
      ) + DEFAULT_TIMEOUTS.sampleInstances
    );

    if (result.type === 'sampleInstancesResult') {
      return result.payload;
    }

    throw pluginError('sampleInstancesResult', result);
  }

  async recordViewportAsync(
    options: RecordViewportRequest
  ): Promise<RecordViewportResultMessage['payload']> {
    const result = await this._invokeAsync(
      'recordViewport',
      options,
      Math.ceil(options.duration * 1000) + DEFAULT_TIMEOUTS.recordViewport
    );

    if (result.type === 'recordViewportResult') {
      return result.payload;
    }

    throw pluginError('recordViewportResult', result);
  }

  /** Search the source of every script for a pattern. */
  async grepScriptsAsync(
    options: GrepScriptsRequest
  ): Promise<GrepScriptsResultMessage['payload']> {
    const result = await this._invokeAsync(
      'grepScripts',
      options,
      DEFAULT_TIMEOUTS.grepScripts
    );

    if (result.type === 'grepScriptsResult') {
      return result.payload;
    }

    throw pluginError('grepScriptsResult', result);
  }

  /** Serialize the instances at `paths` into one binary model (.rbxm). */
  async exportInstancesAsync(paths: string[]): Promise<ExportInstancesResult> {
    const result = await this._invokeAsync(
      'exportInstances',
      { paths },
      DEFAULT_TIMEOUTS.exportInstances
    );

    if (result.type === 'exportInstancesResult') {
      return { data: result.payload.data, instances: result.payload.instances };
    }

    throw pluginError('exportInstancesResult', result);
  }

  /** Insert a binary model (.rbxm), base64-encoded, under `parentPath`. */
  async importInstancesAsync(
    data: string,
    parentPath: string
  ): Promise<ImportInstancesResult> {
    const result = await this._invokeAsync(
      'importInstances',
      { data, parentPath },
      DEFAULT_TIMEOUTS.importInstances
    );

    if (result.type === 'importInstancesResult') {
      return { instances: result.payload.instances };
    }

    throw pluginError('importInstancesResult', result);
  }

  /**
   * Install a managed plugin into this edit session's PluginHost, replacing
   * what is installed as `pluginId` unless it has the same hash.
   */
  async installPluginAsync(
    pluginId: string,
    hash: string,
    data: Buffer
  ): Promise<InstallPluginResultMessage['payload']> {
    this._assertConnected();

    const result = await this._sendAsync(
      {
        type: 'installPlugin',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: { pluginId, hash, data: data.toString('base64') },
      },
      DEFAULT_TIMEOUTS.installPlugin
    );

    if (result.type === 'installPluginResult') {
      return result.payload;
    }

    throw pluginError('installPluginResult', result);
  }

  /** Unload a managed plugin from this edit session's PluginHost. */
  async uninstallPluginAsync(
    pluginId: string
  ): Promise<UninstallPluginResultMessage['payload']> {
    this._assertConnected();

    const result = await this._sendAsync(
      {
        type: 'uninstallPlugin',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: { pluginId },
      },
      DEFAULT_TIMEOUTS.uninstallPlugin
    );

    if (result.type === 'uninstallPluginResult') {
      return result.payload;
    }

    throw pluginError('uninstallPluginResult', result);
  }

  /**
   * Add a file to the managed plugin `pluginId` in this edit session, which
   * runs once and stays until a file with the same name replaces it or the
   * plugin unloads. A file with the same name and hash is skipped.
   */
  async installScriptAsync(
    pluginId: string,
    name: string,
    hash: string,
    source: string,
    parentPath?: string[]
  ): Promise<InstallScriptResultMessage['payload']> {
    this._assertConnected();

    const result = await this._sendAsync(
      {
        type: 'installScript',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: {
          pluginId,
          name,
          hash,
          source,
          ...(parentPath ? { parentPath } : {}),
        },
      },
      DEFAULT_TIMEOUTS.installScript
    );

    if (result.type === 'installScriptResult') {
      return result.payload;
    }

    throw pluginError('installScriptResult', result);
  }

  /** Remove a file added to a managed plugin with `installScriptAsync`. */
  async removeScriptAsync(
    pluginId: string,
    name: string
  ): Promise<RemoveScriptResultMessage['payload']> {
    this._assertConnected();

    const result = await this._sendAsync(
      {
        type: 'removeScript',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: { pluginId, name },
      },
      DEFAULT_TIMEOUTS.removeScript
    );

    if (result.type === 'removeScriptResult') {
      return result.payload;
    }

    throw pluginError('removeScriptResult', result);
  }

  /**
   * Run the handler `name` that the managed plugin `pluginId` registered,
   * and return its reply as it came, for the caller to read in that plugin's
   * terms.
   */
  async invokePluginActionAsync(
    pluginId: string,
    name: string,
    payload: object,
    timeoutMs: number
  ): Promise<PluginMessage> {
    this._assertConnected();

    return this._sendAsync(
      {
        type: 'invokeAction',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: { pluginId, name, payload },
      },
      timeoutMs,
      name
    );
  }

  /** The managed plugins this session's PluginHost runs. */
  async listPluginsAsync(): Promise<ManagedPluginInfo[]> {
    this._assertConnected();

    const result = await this._sendAsync(
      {
        type: 'listPlugins',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: { verbose: OutputHelper.isVerbose() },
      },
      DEFAULT_TIMEOUTS.listPlugins
    );

    if (result.type === 'listPluginsResult') {
      return result.payload.plugins;
    }

    throw pluginError('listPluginsResult', result);
  }

  /**
   * Start a playtest from this edit session. Resolves when the playtest
   * ends, not when it starts: StudioTestService only reports a refusal to
   * start (a playtest already running) by failing the call that would have
   * waited for the end.
   */
  async runPlaytestAsync(
    mode: PlaytestMode,
    playtestId: string,
    bridgePort: number,
    timeoutMs: number,
    players?: number,
    bridge?: PlaytestBridgePayload
  ): Promise<PlaytestEndResult> {
    this._assertConnected();
    // The plugin plants the actions plugin it runs into the playtest
    await this._ensureActionsPluginAsync();

    const result = await this._sendAsync(
      {
        type: 'startPlaytest',
        sessionId: this._info.sessionId,
        requestId: randomUUID(),
        payload: {
          mode,
          playtestId,
          bridgePort,
          instanceId: this._info.instanceId,
          plugins: [ACTIONS_PLUGIN_ID],
          ...(players !== undefined ? { players } : {}),
          ...(bridge ? { bridge } : {}),
        },
      },
      timeoutMs
    );

    if (result.type === 'playtestEnded') {
      return {
        playtestId: result.payload.playtestId,
        success: result.payload.success,
        error: result.payload.error,
      };
    }

    throw pluginError('playtestEnded', result);
  }

  /** End the playtest this server session belongs to. */
  async endPlaytestAsync(): Promise<EndPlaytestResult> {
    const result = await this._invokeAsync(
      'endPlaytest',
      {},
      DEFAULT_TIMEOUTS.endPlaytest
    );

    if (result.type === 'endPlaytestResult') {
      return {
        playtestId: result.payload.playtestId,
        mode: result.payload.mode,
        players: result.payload.players,
      };
    }

    throw pluginError('endPlaytestResult', result);
  }

  /**
   * Read or change the players of the playtest this session belongs to.
   * `timeoutMs` bounds the whole request, including any wait in the plugin.
   */
  async playtestPlayersAsync(
    request: PlaytestPlayersRequest,
    timeoutMs: number
  ): Promise<PlaytestPlayersResult> {
    const result = await this._invokeAsync(
      'playtestPlayers',
      request,
      timeoutMs
    );

    if (result.type === 'playtestPlayersResult') {
      return {
        players: result.payload.players ?? [],
        remaining: result.payload.remaining ?? [],
      };
    }

    throw pluginError('playtestPlayersResult', result);
  }

  /**
   * Stop warning that this playtest runs outdated actions, for a command that
   * is about to end it anyway.
   */
  ignoreOutdatedActions(): void {
    this._ignoresOutdatedActions = true;
  }

  /** Run one of studio-bridge's actions, which the actions plugin registered. */
  private async _invokeAsync(
    name: string,
    payload: object,
    timeoutMs: number
  ): Promise<PluginMessage> {
    this._assertConnected();
    const runningHash = await this._ensureActionsPluginAsync();
    if (this.context !== 'edit' && !this._ignoresOutdatedActions) {
      await warnIfActionOutdatedAsync(name, runningHash);
    }

    const reply = await this._sendInvokeAsync(name, payload, timeoutMs);
    if (!isUnknownPlugin(reply) || this.context !== 'edit') {
      return reply;
    }

    // The plugin reloaded since, and lost what was installed into it
    this._actionsPluginReady = undefined;
    await this._ensureActionsPluginAsync();
    return this._sendInvokeAsync(name, payload, timeoutMs);
  }

  private _sendInvokeAsync(
    name: string,
    payload: object,
    timeoutMs: number
  ): Promise<PluginMessage> {
    return this.invokePluginActionAsync(
      ACTIONS_PLUGIN_ID,
      name,
      payload,
      timeoutMs
    );
  }

  private _ensureActionsPluginAsync(): Promise<string | undefined> {
    this._actionsPluginReady ??= ensureActionsPluginAsync(
      this,
      this.context
    ).catch((err) => {
      this._actionsPluginReady = undefined;
      throw err;
    });
    return this._actionsPluginReady;
  }

  private async _sendAsync(
    message: ServerMessage,
    timeoutMs: number,
    actionName: string = message.type
  ): Promise<PluginMessage> {
    let reply: PluginMessage;
    try {
      reply = await this._handle.sendActionAsync<PluginMessage>(
        message,
        timeoutMs
      );
    } catch (err) {
      if (err instanceof RequestTimeoutError) {
        throw new ActionTimeoutError(
          actionName,
          timeoutMs,
          this._info.sessionId
        );
      }
      if (!(err instanceof StudioBridgeError) && !this._handle.isConnected) {
        throw new SessionDisconnectedError(this._info.sessionId);
      }
      throw err;
    }
    if (reply.type === 'error' && reply.payload?.code === 'TIMEOUT') {
      throw new ActionTimeoutError(actionName, timeoutMs, this._info.sessionId);
    }
    return reply;
  }

  private _assertConnected(): void {
    if (!this._handle.isConnected) {
      throw new SessionDisconnectedError(this._info.sessionId);
    }
  }
}

function isUnknownPlugin(reply: PluginMessage): boolean {
  return reply.type === 'error' && reply.payload?.code === 'UNKNOWN_PLUGIN';
}

function _formatMiB(bytes: number): string {
  return `${(bytes / (1024 * 1024)).toFixed(1)} MiB`;
}
