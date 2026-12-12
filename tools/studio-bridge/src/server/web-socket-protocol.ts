/**
 * WebSocket message protocol shared between the Node.js server and the Roblox
 * Studio plugin. All messages are JSON-encoded: `{ type: string, sessionId: string, payload: object }`.
 */

export type OutputLevel = 'Print' | 'Info' | 'Warning' | 'Error';

export type StudioState =
  | 'Edit'
  | 'Play'
  | 'Paused'
  | 'Run'
  | 'Server'
  | 'Client';

export type PluginContext = 'edit' | 'client' | 'server';

/**
 * The largest message a bridge socket accepts. The plugin refuses to send a
 * reply over half this with RESULT_TOO_LARGE, so a large result fails its own
 * request instead of closing the socket under every request in flight.
 * Studio itself sends messages of at least 512 MiB.
 */
export const MAX_MESSAGE_BYTES = 512 * 1024 * 1024;

export const MAX_EXECUTE_INPUT_BYTES = 192 * 1024 * 1024;

/** The message types the studio-bridge plugin itself answers. */
export type Capability =
  | 'heartbeat'
  | 'installPlugin'
  | 'uninstallPlugin'
  | 'installScript'
  | 'removeScript'
  | 'listPlugins'
  | 'invokeAction'
  | 'startPlaytest';

export type ErrorCode =
  | 'UNKNOWN_REQUEST'
  | 'INVALID_PAYLOAD'
  | 'TIMEOUT'
  | 'CAPABILITY_NOT_SUPPORTED'
  | 'INSTANCE_NOT_FOUND'
  | 'PROPERTY_NOT_FOUND'
  | 'SCREENSHOT_FAILED'
  | 'RESULT_TOO_LARGE'
  | 'SCRIPT_LOAD_ERROR'
  | 'SCRIPT_RUNTIME_ERROR'
  | 'SCRIPT_TIMEOUT'
  | 'BUSY'
  | 'SESSION_MISMATCH'
  | 'UNKNOWN_PLUGIN'
  | 'INTERNAL_ERROR';

export type SerializedValue =
  | string
  | number
  | boolean
  | null
  | { type: 'Vector3'; value: [number, number, number] }
  | { type: 'Vector2'; value: [number, number] }
  | {
      type: 'CFrame';
      value: [
        number,
        number,
        number,
        number,
        number,
        number,
        number,
        number,
        number,
        number,
        number,
        number
      ];
    }
  | { type: 'Color3'; value: [number, number, number] }
  | { type: 'UDim2'; value: [number, number, number, number] }
  | { type: 'UDim'; value: [number, number] }
  | { type: 'BrickColor'; name: string; value: number }
  | { type: 'EnumItem'; enum: string; name: string; value: number }
  | { type: 'Instance'; className: string; path: string }
  | { type: 'Unsupported'; typeName: string; toString: string };

/**
 * A value returned by an executed script, marshalled for the wire: everything
 * `SerializedValue` covers, plus tables, which the plugin walks recursively
 * (array-like tables stay arrays, anything else becomes an object with string
 * keys).
 *
 * `{ type: 'Nil' }` stands in for a `nil` return value: a JSON array cannot
 * hold a hole, and dropping the entry would silently shift every value after
 * it, misreporting which value was returned where.
 */
export type SerializedReturnValue =
  | SerializedValue
  | { type: 'Nil' }
  | SerializedReturnValue[]
  | { [key: string]: SerializedReturnValue };

/** An instance `inspectInstance` serialized, down to the depth asked for. */
export interface InspectedInstance {
  name: string;
  className: string;
  path: string;
  properties: ShownValue[];
  attributes: ShownValue[];
  childCount: number;
  children?: InspectedInstance[];
}

/** A property or attribute as `inspectInstance` shows it. */
export interface ShownValue {
  name: string;
  text: string;
  value: unknown;
}

interface BaseMessage {
  type: string;
  sessionId: string;
}

interface RequestMessage extends BaseMessage {
  requestId: string;
}

interface PushMessage extends BaseMessage {
  // no requestId
}

export interface ScriptCompleteMessage extends BaseMessage {
  type: 'scriptComplete';
  requestId?: string;
  payload: {
    success: boolean;
    error?: string;
    /** Where a runtime error was thrown, as `debug.traceback` prints it. */
    traceback?: string;
    output?: Array<{ level: string; body: string; timestamp: number }>;
    /**
     * Everything the script returned, in order, marshalled by the plugin.
     * Absent when the plugin never reported a return channel (a script that
     * failed before returning) — distinct from `[]`,
     * which means the script ran and returned nothing.
     */
    returnValues?: SerializedReturnValue[];
    ranAs?: RunAs;
  };
}

export interface RegisterMessage extends PushMessage {
  type: 'register';
  payload: {
    pluginVersion: string;
    instanceId: string;
    placeName: string;
    placeFile?: string;
    state: StudioState;
    /** Which DataModel the plugin runs in. Older plugins leave it out. */
    context?: PluginContext;
    pid?: number;
    /** Set when `process run` launched this Studio, from the place it opened. */
    launchId?: string;
    /** The player of a multiplayer test client. */
    playerName?: string;
    /** The playtest studio-bridge started this session's DataModel for. */
    playtestId?: string;
    capabilities: Capability[];
  };
}

export interface StateResultMessage extends RequestMessage {
  type: 'stateResult';
  payload: {
    state: StudioState;
    placeId: number;
    placeName: string;
    gameId: number;
    /** The camera's viewport in pixels. Absent without a camera. */
    viewportSize?: [number, number];
    /** Studio's version, such as `0.744.0.7440803`. Absent from older plugins. */
    studioVersion?: string;
  };
}

export interface ScreenshotResultMessage extends RequestMessage {
  type: 'screenshotResult';
  payload: {
    data: string;
    format: 'png';
    width: number;
    height: number;
  };
}

/** The one instance `inspectInstance` picked out. */
export interface InspectInstanceResultMessage extends RequestMessage {
  type: 'inspectInstanceResult';
  payload: {
    instance: InspectedInstance;
  };
}

/** The `details` of the error when a query or `--root` that must pick out one instance matches several. */
export interface InstanceMatchesDetails {
  matches: InstanceRef[];
  total: number;
}

export interface ExportInstancesResultMessage extends RequestMessage {
  type: 'exportInstancesResult';
  payload: {
    /** The binary model (.rbxm), base64-encoded. */
    data: string;
    instances: InstanceRef[];
  };
}

export interface ImportInstancesResultMessage extends RequestMessage {
  type: 'importInstancesResult';
  payload: {
    instances: InstanceRef[];
  };
}

/** An instance in a list of instances an action reports (InstanceRef.lua). */
export interface InstanceRef {
  path: string;
  segments: string[];
  className: string;
}

export interface FindInstancesResultMessage extends RequestMessage {
  type: 'findInstancesResult';
  payload: {
    instances: InstanceRef[];
    /** How many instances were looked at. */
    searched: number;
    total: number;
    truncated: boolean;
  };
}

/** A value `sampleInstances` read. */
export type SampleValue = number | boolean | string;

interface SampleRowBase {
  t: number;
  frame: number;
  path: string;
}

/** A value read. */
export interface SampleValueRow extends SampleRowBase {
  kind: 'value';
  property: string;
  value: SampleValue;
}

/** An instance that entered or left what is watched. */
export interface SampleMembershipRow extends SampleRowBase {
  kind: 'added' | 'removed';
}

/** Changes counted rather than read, when too many came at once. */
export interface SampleRollupRow extends SampleRowBase {
  kind: 'rollup';
  property?: string;
  count: number;
  instances: number;
  example?: string;
  value?: string;
}

export type SampleRow = SampleValueRow | SampleMembershipRow | SampleRollupRow;

/** What `sampleInstances` watched. */
export type SampleScope = 'query' | 'selection' | 'place';

/** Which frame event a recording stepped on. */
export type RecordingClock = 'renderStep' | 'heartbeat';

/** What every recording reports about its window of frames. */
export interface RecordingStats {
  frameCount: number;
  elapsed: number;
  truncated: boolean;
  clock: RecordingClock;
}

export interface SampleInstancesResultMessage extends RequestMessage {
  type: 'sampleInstancesResult';
  payload: RecordingStats & {
    instances: InstanceRef[];
    scope: SampleScope;
    watched: number;
    rows: SampleRow[];
    refs: Record<string, InstanceRef>;
    omitted: number;
    recorded: number;
    ended?: boolean;
  };
}

export interface RecordedViewportFrame {
  t: number;
  frame: number;
  width: number;
  height: number;
  format: 'png' | 'rgba';
  data: string;
}

/** A capture `recordViewport` made but could not read. */
export interface SkippedViewportFrame {
  t: number;
  frame: number;
  reason: string;
}

export interface RecordViewportResultMessage extends RequestMessage {
  type: 'recordViewportResult';
  payload: RecordingStats & {
    frames: RecordedViewportFrame[];
    skipped: SkippedViewportFrame[];
    requested: number;
  };
}

/** A matching line, with the script it is in. */
export interface GrepMatch extends InstanceRef {
  line: number;
  text: string;
}

export interface GrepScriptsResultMessage extends RequestMessage {
  type: 'grepScriptsResult';
  payload: {
    matches: GrepMatch[];
    searched: number;
    total: number;
    scripts: number;
    truncated: boolean;
  };
}

export interface LogsResultMessage extends RequestMessage {
  type: 'logsResult';
  payload: {
    entries: Array<{
      level: OutputLevel;
      body: string;
      timestamp: number;
      /** With groupRepeats: how many identical entries in a row this stands for. */
      repeats?: number;
      /** With groupRepeats: when the last of the repeats was logged. */
      lastTimestamp?: number;
    }>;
    total: number;
    bufferCapacity: number;
  };
}

export interface StateChangeMessage extends PushMessage {
  type: 'stateChange';
  payload: {
    previousState: StudioState;
    newState: StudioState;
    timestamp: number;
  };
}

export interface HeartbeatMessage extends PushMessage {
  type: 'heartbeat';
  payload: {
    uptimeMs: number;
    state: StudioState;
    pendingRequests: number;
  };
}

export interface InstallPluginResultMessage extends RequestMessage {
  type: 'installPluginResult';
  payload: {
    pluginId: string;
    hash: string;
    /** Already installed with this hash, so nothing changed. */
    skipped: boolean;
  };
}

export interface UninstallPluginResultMessage extends RequestMessage {
  type: 'uninstallPluginResult';
  payload: {
    pluginId: string;
    /** Whether it was installed. */
    uninstalled: boolean;
  };
}

export interface InstallScriptResultMessage extends RequestMessage {
  type: 'installScriptResult';
  payload: {
    pluginId: string;
    name: string;
    hash: string;
    /** Already added with this hash, so nothing changed. */
    skipped: boolean;
  };
}

export interface RemoveScriptResultMessage extends RequestMessage {
  type: 'removeScriptResult';
  payload: {
    pluginId: string;
    name: string;
    /** Whether it was added. */
    removed: boolean;
  };
}

/** What an action registered with `RegisterAction` returned. */
export interface ActionResultMessage extends RequestMessage {
  type: 'actionResult';
  payload: {
    /** Whatever the action returned, serialized like `console exec`'s. */
    returnValues: SerializedReturnValue[];
  };
}

export interface ListPluginsResultMessage extends RequestMessage {
  type: 'listPluginsResult';
  payload: {
    plugins: ManagedPluginInfo[];
  };
}

/** A managed plugin a session's PluginHost runs. */
export interface ManagedPluginInfo {
  pluginId: string;
  hash: string;
  definitions: HandlerDefinition[];
  /** Files added with `action run -f`, which stay until replaced. */
  scripts: ManagedScriptInfo[];
}

/** A file added to a managed plugin with `action run -f`. */
export interface ManagedScriptInfo {
  name: string;
  hash: string;
}

/** What a plugin registered through StudioBridgeRegistry, in Cmdr's shape. */
export interface HandlerDefinition {
  Name: string;
  Description: string;
  Args: HandlerArgument[];
  ResponseType?: string;
}

export interface HandlerArgument {
  Type: string;
  Name: string;
  Description: string;
  Optional?: boolean;
  Default?: unknown;
}

export type PlaytestMode = 'play' | 'run';

export interface PlaytestEndedMessage extends RequestMessage {
  type: 'playtestEnded';
  payload: {
    playtestId: string;
    success: boolean;
    error?: string;
  };
}

export interface EndPlaytestResultMessage extends RequestMessage {
  type: 'endPlaytestResult';
  payload: {
    playtestId?: string;
    /** Absent from plugins older than this field. */
    mode?: PlaytestMode;
    /** How many players a multiplayer test started with. */
    players?: number;
  };
}

export interface PlaytestPlayerPayload {
  name: string;
  userId: number;
  displayName: string;
}

export interface PlaytestPlayersResultMessage extends RequestMessage {
  type: 'playtestPlayersResult';
  payload: {
    /** The players `list` found or `add` added. */
    players?: PlaytestPlayerPayload[];
    /** The players `remove` waited for that had not left by its timeout. */
    remaining?: string[];
  };
}

export interface PluginErrorMessage extends BaseMessage {
  type: 'error';
  requestId?: string;
  payload: {
    code: ErrorCode;
    message: string;
    details?: unknown;
  };
}

export type PluginMessage =
  | ScriptCompleteMessage
  | RegisterMessage
  | StateResultMessage
  | ScreenshotResultMessage
  | InspectInstanceResultMessage
  | ExportInstancesResultMessage
  | ImportInstancesResultMessage
  | FindInstancesResultMessage
  | SampleInstancesResultMessage
  | RecordViewportResultMessage
  | GrepScriptsResultMessage
  | LogsResultMessage
  | StateChangeMessage
  | HeartbeatMessage
  | InstallPluginResultMessage
  | UninstallPluginResultMessage
  | InstallScriptResultMessage
  | RemoveScriptResultMessage
  | ActionResultMessage
  | ListPluginsResultMessage
  | PlaytestEndedMessage
  | EndPlaytestResultMessage
  | PlaytestPlayersResultMessage
  | PluginErrorMessage;

export type ExecuteRequest = {
  script: string;
  /** The plugin cancels the script once it runs this long. */
  timeoutMs?: number;
  /** Passed to the script as `...`. */
  args?: string[];
  /** Base64 files, passed to the script as buffers in `...` before `args`. */
  inputs?: string[];
  runAs?: RunAs;
  /** Run the code as one of this managed plugin's Scripts. Edit only. */
  pluginId?: string;
};

export type RunAs = 'plugin' | 'game' | 'mcp';

export interface ShutdownMessage extends PushMessage {
  type: 'shutdown';
  payload: Record<string, never>;
}

export type QueryStateRequest = Record<string, never>;

/** `[x, y, width, height]` in capture pixels. */
export type ViewportRegion = [number, number, number, number];

/** How a capture is cropped and scaled before its pixels are read. */
export interface ViewportReadOptions {
  region?: ViewportRegion;
  scale?: number;
}

export type CaptureScreenshotRequest = ViewportReadOptions & {
  format?: 'png';
};

export type ExportInstancesRequest = {
  paths: string[];
};

export type ImportInstancesRequest = {
  /** The binary model (.rbxm), base64-encoded. */
  data: string;
  parentPath: string;
};

/** What the plugin's `InstanceQuery` module matches on. */
export interface InstanceQuery {
  root?: string;
  query?: string;
  selector?: string;
  grep?: string;
  luaPattern?: boolean;
  caseSensitive?: boolean;
}

/** What the plugin's `FrameRecorder` module takes. */
export interface RecordingOptions {
  trigger?: string;
  duration: number;
  fps?: number;
  maxFrames?: number;
}

export type FindInstancesRequest = InstanceQuery & {
  limit?: number;
};

/** Keeps a `sampleInstances` recording running in Studio between requests. */
export interface SampleWatch {
  id: string;
  wait?: number;
  stop?: boolean;
}

export type SampleInstancesRequest = InstanceQuery &
  Omit<RecordingOptions, 'duration'> & {
    duration?: number;
    selection?: boolean;
    properties?: string[];
    attributes?: string[];
    watch?: SampleWatch;
  };

export type RecordViewportRequest = RecordingOptions & ViewportReadOptions;

export type GrepScriptsRequest = Pick<
  InstanceQuery,
  'root' | 'query' | 'selector'
> & {
  pattern: string;
  /** Treat `pattern` as a Lua pattern instead of plain text. */
  luaPattern?: boolean;
  caseSensitive?: boolean;
  limit?: number;
};

export type InspectInstanceRequest = Omit<
  InstanceQuery,
  'grep' | 'luaPattern' | 'caseSensitive'
> & {
  selection?: boolean;
  depth?: number;
  properties?: boolean;
  attributes?: boolean;
};

export type QueryLogsRequest = {
  count?: number;
  direction?: 'head' | 'tail';
  levels?: OutputLevel[];
  includeInternal?: boolean;
  /** Only entries logged at or after this time, in epoch seconds. */
  since?: number;
  /** Collapse identical consecutive entries, before `count` applies. */
  groupRepeats?: boolean;
};

export interface InstallPluginMessage extends RequestMessage {
  type: 'installPlugin';
  payload: {
    pluginId: string;
    hash: string;
    /** The managed plugin's `.rbxm`, base64-encoded. */
    data: string;
  };
}

export interface UninstallPluginMessage extends RequestMessage {
  type: 'uninstallPlugin';
  payload: {
    pluginId: string;
  };
}

export interface InstallScriptMessage extends RequestMessage {
  type: 'installScript';
  payload: {
    pluginId: string;
    /** The Script's name, which a later file with the same name replaces. */
    name: string;
    hash: string;
    source: string;
  };
}

export interface RemoveScriptMessage extends RequestMessage {
  type: 'removeScript';
  payload: {
    pluginId: string;
    name: string;
  };
}

export interface ListPluginsMessage extends RequestMessage {
  type: 'listPlugins';
  payload: {
    /** Whether the plugin logs its own progress. */
    verbose?: boolean;
  };
}

/**
 * Runs the handler `name` that the managed plugin `pluginId` registered. The
 * reply is the handler's own message, such as `scriptComplete` for `execute`.
 */
export interface InvokeActionMessage extends BaseMessage {
  type: 'invokeAction';
  requestId?: string;
  payload: {
    pluginId: string;
    name: string;
    payload: object;
  };
}

export interface StartPlaytestMessage extends RequestMessage {
  type: 'startPlaytest';
  payload: {
    mode: PlaytestMode;
    playtestId: string;
    /** Handed to the playtest's DataModels, which can't discover the bridge themselves. */
    bridgePort: number;
    /** The edit session's instance id, which the playtest's sessions register under. */
    instanceId: string;
    /** Starts a multiplayer test, a server and a client process per player. */
    players?: number;
    /** Managed plugins to plant, which every session of the playtest starts. */
    plugins?: string[];
    bridge?: PlaytestBridgePayload;
  };
}

/** What a `startPlaytest` plants beside the plugin's copy. */
export interface PlaytestBridgePayload {
  precompiled: string[];
  client?: boolean;
}

export type EndPlaytestRequest = Record<string, never>;

export type PlaytestPlayersRequest =
  | { op: 'list' }
  | { op: 'add'; count: number; timeoutSec: number }
  | { op: 'remove'; kick: string[]; names: string[]; timeoutSec: number }
  | { op: 'leave' };

export interface ServerErrorMessage extends BaseMessage {
  type: 'error';
  requestId?: string;
  payload: {
    code: ErrorCode;
    message: string;
    details?: unknown;
  };
}

export type ServerMessage =
  | ShutdownMessage
  | InstallPluginMessage
  | UninstallPluginMessage
  | InstallScriptMessage
  | RemoveScriptMessage
  | ListPluginsMessage
  | InvokeActionMessage
  | StartPlaytestMessage
  | ServerErrorMessage;

export function encodeMessage(msg: ServerMessage): string {
  return JSON.stringify(msg);
}

function isViewportSize(value: unknown): value is [number, number] {
  return (
    Array.isArray(value) &&
    value.length === 2 &&
    value.every((item) => typeof item === 'number')
  );
}

function decodeRecordingStats(
  payload: Record<string, unknown>
): RecordingStats {
  return {
    frameCount: typeof payload.frameCount === 'number' ? payload.frameCount : 0,
    elapsed: typeof payload.elapsed === 'number' ? payload.elapsed : 0,
    truncated: payload.truncated === true,
    clock: payload.clock === 'heartbeat' ? 'heartbeat' : 'renderStep',
  };
}

function isArrayOf<T>(
  value: unknown,
  isItem: (item: unknown) => item is T
): value is T[] {
  return Array.isArray(value) && value.every(isItem);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isSampleRow(value: unknown): value is SampleRow {
  if (
    !isRecord(value) ||
    typeof value.t !== 'number' ||
    typeof value.frame !== 'number' ||
    typeof value.path !== 'string'
  ) {
    return false;
  }
  switch (value.kind) {
    case 'value':
      return (
        typeof value.property === 'string' &&
        ['number', 'boolean', 'string'].includes(typeof value.value)
      );
    case 'added':
    case 'removed':
      return true;
    case 'rollup':
      return (
        typeof value.count === 'number' && typeof value.instances === 'number'
      );
    default:
      return false;
  }
}

function decodeSampleScope(value: unknown): SampleScope {
  return value === 'selection' || value === 'place' ? value : 'query';
}

function isRecordedViewportFrame(
  value: unknown
): value is RecordedViewportFrame {
  return (
    isRecord(value) &&
    typeof value.t === 'number' &&
    typeof value.frame === 'number' &&
    typeof value.width === 'number' &&
    typeof value.height === 'number' &&
    (value.format === 'png' || value.format === 'rgba') &&
    typeof value.data === 'string'
  );
}

function isSkippedViewportFrame(value: unknown): value is SkippedViewportFrame {
  return (
    isRecord(value) &&
    typeof value.t === 'number' &&
    typeof value.frame === 'number' &&
    typeof value.reason === 'string'
  );
}

function isInstanceRef(value: unknown): value is InstanceRef {
  return (
    isRecord(value) &&
    typeof value.path === 'string' &&
    isStringArray(value.segments) &&
    typeof value.className === 'string'
  );
}

function decodeInstanceRefs(value: unknown): Record<string, InstanceRef> {
  const refs: Record<string, InstanceRef> = {};
  if (isRecord(value)) {
    for (const [path, ref] of Object.entries(value)) {
      if (isInstanceRef(ref)) refs[path] = ref;
    }
  }
  return refs;
}

function isGrepMatch(value: unknown): value is GrepMatch {
  return (
    isInstanceRef(value) &&
    typeof (value as Partial<GrepMatch>).line === 'number' &&
    typeof (value as Partial<GrepMatch>).text === 'string'
  );
}

function isHandlerDefinition(value: unknown): value is HandlerDefinition {
  return (
    isRecord(value) &&
    typeof value.Name === 'string' &&
    typeof value.Description === 'string' &&
    Array.isArray(value.Args) &&
    (value.ResponseType === undefined || typeof value.ResponseType === 'string')
  );
}

function isManagedScriptInfo(value: unknown): value is ManagedScriptInfo {
  return (
    isRecord(value) &&
    typeof value.name === 'string' &&
    typeof value.hash === 'string'
  );
}

function decodeManagedPluginInfo(value: unknown): ManagedPluginInfo | null {
  if (
    !isRecord(value) ||
    typeof value.pluginId !== 'string' ||
    typeof value.hash !== 'string' ||
    !isArrayOf(value.definitions, isHandlerDefinition)
  ) {
    return null;
  }
  return {
    pluginId: value.pluginId,
    hash: value.hash,
    definitions: value.definitions,
    // A host plugin from before files could be added sends none
    scripts: Array.isArray(value.scripts)
      ? value.scripts.filter(isManagedScriptInfo)
      : [],
  };
}

function isStringArray(value: unknown): value is string[] {
  return (
    Array.isArray(value) && value.every((item) => typeof item === 'string')
  );
}

export function decodePluginMessage(raw: string): PluginMessage | null {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return null;
  }

  if (typeof parsed !== 'object' || parsed === null) {
    return null;
  }

  const obj = parsed as Record<string, unknown>;
  if (
    typeof obj.type !== 'string' ||
    typeof obj.payload !== 'object' ||
    obj.payload === null
  ) {
    return null;
  }

  if (typeof obj.sessionId !== 'string') {
    return null;
  }

  const { type, sessionId, payload } = obj as {
    type: string;
    sessionId: string;
    payload: Record<string, unknown>;
  };
  const requestId =
    typeof obj.requestId === 'string' ? obj.requestId : undefined;

  switch (type) {
    case 'scriptComplete':
      if (typeof payload.success === 'boolean') {
        const output = Array.isArray(payload.output)
          ? (payload.output as Array<Record<string, unknown>>)
              .filter(
                (e): e is { level: string; body: string; timestamp: number } =>
                  typeof e === 'object' &&
                  e !== null &&
                  typeof e.level === 'string' &&
                  typeof e.body === 'string'
              )
              .map((e) => ({
                level: e.level,
                body: e.body,
                timestamp: typeof e.timestamp === 'number' ? e.timestamp : 0,
              }))
          : undefined;
        // The values themselves are whatever the script returned, so they are
        // carried through as-is; only the array wrapper is checked.
        const returnValues = Array.isArray(payload.returnValues)
          ? (payload.returnValues as SerializedReturnValue[])
          : undefined;
        return {
          type: 'scriptComplete',
          sessionId,
          ...(requestId !== undefined ? { requestId } : {}),
          payload: {
            success: payload.success,
            error:
              typeof payload.error === 'string' ? payload.error : undefined,
            traceback:
              typeof payload.traceback === 'string'
                ? payload.traceback
                : undefined,
            output,
            returnValues,
            ...(payload.ranAs === 'plugin' ||
            payload.ranAs === 'game' ||
            payload.ranAs === 'mcp'
              ? { ranAs: payload.ranAs }
              : {}),
          },
        };
      }
      return null;

    case 'register': {
      if (
        typeof payload.pluginVersion !== 'string' ||
        typeof payload.instanceId !== 'string' ||
        typeof payload.placeName !== 'string' ||
        !Array.isArray(payload.capabilities)
      ) {
        return null;
      }
      const stateVal = payload.state;
      if (typeof stateVal !== 'string') return null;
      return {
        type: 'register',
        sessionId,
        payload: {
          pluginVersion: payload.pluginVersion,
          instanceId: payload.instanceId,
          placeName: payload.placeName,
          placeFile:
            typeof payload.placeFile === 'string'
              ? payload.placeFile
              : undefined,
          state: stateVal as StudioState,
          context:
            payload.context === 'edit' ||
            payload.context === 'client' ||
            payload.context === 'server'
              ? payload.context
              : undefined,
          pid: typeof payload.pid === 'number' ? payload.pid : undefined,
          launchId:
            typeof payload.launchId === 'string' ? payload.launchId : undefined,
          playerName:
            typeof payload.playerName === 'string'
              ? payload.playerName
              : undefined,
          playtestId:
            typeof payload.playtestId === 'string'
              ? payload.playtestId
              : undefined,
          capabilities: payload.capabilities as Capability[],
        },
      };
    }

    case 'stateResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.state !== 'string' ||
        typeof payload.placeId !== 'number' ||
        typeof payload.placeName !== 'string' ||
        typeof payload.gameId !== 'number'
      ) {
        return null;
      }
      return {
        type: 'stateResult',
        sessionId,
        requestId,
        payload: {
          state: payload.state as StudioState,
          placeId: payload.placeId,
          placeName: payload.placeName,
          gameId: payload.gameId,
          viewportSize: isViewportSize(payload.viewportSize)
            ? payload.viewportSize
            : undefined,
          studioVersion:
            typeof payload.studioVersion === 'string'
              ? payload.studioVersion
              : undefined,
        },
      };

    case 'screenshotResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.data !== 'string' ||
        payload.format !== 'png' ||
        typeof payload.width !== 'number' ||
        typeof payload.height !== 'number'
      ) {
        return null;
      }
      return {
        type: 'screenshotResult',
        sessionId,
        requestId,
        payload: {
          data: payload.data,
          format: 'png',
          width: payload.width,
          height: payload.height,
        },
      };

    case 'inspectInstanceResult':
      if (requestId === undefined) return null;
      if (typeof payload.instance !== 'object' || payload.instance === null)
        return null;
      return {
        type: 'inspectInstanceResult',
        sessionId,
        requestId,
        payload: { instance: payload.instance as InspectedInstance },
      };

    case 'exportInstancesResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.data !== 'string' ||
        !isArrayOf(payload.instances, isInstanceRef)
      )
        return null;
      return {
        type: 'exportInstancesResult',
        sessionId,
        requestId,
        payload: { data: payload.data, instances: payload.instances },
      };

    case 'importInstancesResult':
      if (requestId === undefined) return null;
      if (!isArrayOf(payload.instances, isInstanceRef)) return null;
      return {
        type: 'importInstancesResult',
        sessionId,
        requestId,
        payload: { instances: payload.instances },
      };

    case 'findInstancesResult':
      if (requestId === undefined) return null;
      if (!isArrayOf(payload.instances, isInstanceRef)) return null;
      return {
        type: 'findInstancesResult',
        sessionId,
        requestId,
        payload: {
          instances: payload.instances,
          searched: typeof payload.searched === 'number' ? payload.searched : 0,
          total:
            typeof payload.total === 'number'
              ? payload.total
              : payload.instances.length,
          truncated: payload.truncated === true,
        },
      };

    case 'sampleInstancesResult':
      if (requestId === undefined) return null;
      if (
        !isArrayOf(payload.rows, isSampleRow) ||
        !isArrayOf(payload.instances, isInstanceRef)
      )
        return null;
      return {
        type: 'sampleInstancesResult',
        sessionId,
        requestId,
        payload: {
          ...decodeRecordingStats(payload),
          instances: payload.instances,
          scope: decodeSampleScope(payload.scope),
          watched:
            typeof payload.watched === 'number'
              ? payload.watched
              : payload.instances.length,
          rows: payload.rows,
          refs: decodeInstanceRefs(payload.refs),
          omitted: typeof payload.omitted === 'number' ? payload.omitted : 0,
          recorded: typeof payload.recorded === 'number' ? payload.recorded : 0,
          ...(typeof payload.ended === 'boolean'
            ? { ended: payload.ended }
            : {}),
        },
      };

    case 'recordViewportResult':
      if (requestId === undefined) return null;
      if (!isArrayOf(payload.frames, isRecordedViewportFrame)) return null;
      return {
        type: 'recordViewportResult',
        sessionId,
        requestId,
        payload: {
          ...decodeRecordingStats(payload),
          frames: payload.frames,
          skipped: isArrayOf(payload.skipped, isSkippedViewportFrame)
            ? payload.skipped
            : [],
          requested:
            typeof payload.requested === 'number' ? payload.requested : 0,
        },
      };

    case 'grepScriptsResult':
      if (requestId === undefined) return null;
      if (!isArrayOf(payload.matches, isGrepMatch)) return null;
      return {
        type: 'grepScriptsResult',
        sessionId,
        requestId,
        payload: {
          matches: payload.matches,
          searched: typeof payload.searched === 'number' ? payload.searched : 0,
          total:
            typeof payload.total === 'number'
              ? payload.total
              : payload.matches.length,
          scripts: typeof payload.scripts === 'number' ? payload.scripts : 0,
          truncated: payload.truncated === true,
        },
      };

    case 'logsResult':
      if (requestId === undefined) return null;
      if (
        !Array.isArray(payload.entries) ||
        typeof payload.total !== 'number' ||
        typeof payload.bufferCapacity !== 'number'
      ) {
        return null;
      }
      return {
        type: 'logsResult',
        sessionId,
        requestId,
        payload: {
          entries: payload.entries as LogsResultMessage['payload']['entries'],
          total: payload.total,
          bufferCapacity: payload.bufferCapacity,
        },
      };

    case 'stateChange':
      if (
        typeof payload.previousState !== 'string' ||
        typeof payload.newState !== 'string' ||
        typeof payload.timestamp !== 'number'
      ) {
        return null;
      }
      return {
        type: 'stateChange',
        sessionId,
        payload: {
          previousState: payload.previousState as StudioState,
          newState: payload.newState as StudioState,
          timestamp: payload.timestamp,
        },
      };

    case 'heartbeat':
      return {
        type: 'heartbeat',
        sessionId,
        payload: {
          uptimeMs: typeof payload.uptimeMs === 'number' ? payload.uptimeMs : 0,
          state:
            typeof payload.state === 'string'
              ? (payload.state as StudioState)
              : 'Edit',
          pendingRequests:
            typeof payload.pendingRequests === 'number'
              ? payload.pendingRequests
              : 0,
        },
      };

    case 'installPluginResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.hash !== 'string' ||
        typeof payload.skipped !== 'boolean'
      )
        return null;
      return {
        type: 'installPluginResult',
        sessionId,
        requestId,
        payload: {
          pluginId: payload.pluginId,
          hash: payload.hash,
          skipped: payload.skipped,
        },
      };

    case 'uninstallPluginResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.uninstalled !== 'boolean'
      )
        return null;
      return {
        type: 'uninstallPluginResult',
        sessionId,
        requestId,
        payload: {
          pluginId: payload.pluginId,
          uninstalled: payload.uninstalled,
        },
      };

    case 'listPluginsResult': {
      if (requestId === undefined) return null;
      if (!Array.isArray(payload.plugins)) return null;
      const plugins = payload.plugins.map(decodeManagedPluginInfo);
      if (plugins.some((plugin) => plugin === null)) return null;
      return {
        type: 'listPluginsResult',
        sessionId,
        requestId,
        payload: { plugins: plugins as ManagedPluginInfo[] },
      };
    }

    case 'installScriptResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.name !== 'string' ||
        typeof payload.hash !== 'string' ||
        typeof payload.skipped !== 'boolean'
      )
        return null;
      return {
        type: 'installScriptResult',
        sessionId,
        requestId,
        payload: {
          pluginId: payload.pluginId,
          name: payload.name,
          hash: payload.hash,
          skipped: payload.skipped,
        },
      };

    case 'removeScriptResult':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.name !== 'string' ||
        typeof payload.removed !== 'boolean'
      )
        return null;
      return {
        type: 'removeScriptResult',
        sessionId,
        requestId,
        payload: {
          pluginId: payload.pluginId,
          name: payload.name,
          removed: payload.removed,
        },
      };

    case 'actionResult':
      if (requestId === undefined) return null;
      return {
        type: 'actionResult',
        sessionId,
        requestId,
        payload: {
          // The values are whatever the action returned, carried through as-is
          returnValues: Array.isArray(payload.returnValues)
            ? (payload.returnValues as SerializedReturnValue[])
            : [],
        },
      };

    case 'playtestEnded':
      if (requestId === undefined) return null;
      if (
        typeof payload.playtestId !== 'string' ||
        typeof payload.success !== 'boolean'
      )
        return null;
      return {
        type: 'playtestEnded',
        sessionId,
        requestId,
        payload: {
          playtestId: payload.playtestId,
          success: payload.success,
          error: typeof payload.error === 'string' ? payload.error : undefined,
        },
      };

    case 'endPlaytestResult':
      if (requestId === undefined) return null;
      return {
        type: 'endPlaytestResult',
        sessionId,
        requestId,
        payload: {
          playtestId:
            typeof payload.playtestId === 'string'
              ? payload.playtestId
              : undefined,
          mode:
            payload.mode === 'play' || payload.mode === 'run'
              ? payload.mode
              : undefined,
          players:
            typeof payload.players === 'number' ? payload.players : undefined,
        },
      };

    case 'playtestPlayersResult':
      if (requestId === undefined) return null;
      return {
        type: 'playtestPlayersResult',
        sessionId,
        requestId,
        payload: {
          players: Array.isArray(payload.players)
            ? (payload.players as PlaytestPlayerPayload[])
            : undefined,
          remaining: isStringArray(payload.remaining)
            ? payload.remaining
            : undefined,
        },
      };

    case 'error':
      if (
        typeof payload.code !== 'string' ||
        typeof payload.message !== 'string'
      )
        return null;
      return {
        type: 'error',
        sessionId,
        ...(requestId !== undefined ? { requestId } : {}),
        payload: {
          code: payload.code as ErrorCode,
          message: payload.message,
          details: payload.details,
        },
      };

    default:
      return null;
  }
}

export function decodeServerMessage(raw: string): ServerMessage | null {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return null;
  }

  if (typeof parsed !== 'object' || parsed === null) {
    return null;
  }

  const obj = parsed as Record<string, unknown>;
  if (
    typeof obj.type !== 'string' ||
    typeof obj.payload !== 'object' ||
    obj.payload === null
  ) {
    return null;
  }

  if (typeof obj.sessionId !== 'string') {
    return null;
  }

  const { type, sessionId, payload } = obj as {
    type: string;
    sessionId: string;
    payload: Record<string, unknown>;
  };
  const requestId =
    typeof obj.requestId === 'string' ? obj.requestId : undefined;

  switch (type) {
    case 'shutdown':
      return {
        type: 'shutdown',
        sessionId,
        payload: {} as Record<string, never>,
      };

    case 'installPlugin':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.hash !== 'string' ||
        typeof payload.data !== 'string'
      )
        return null;
      return {
        type: 'installPlugin',
        sessionId,
        requestId,
        payload: {
          pluginId: payload.pluginId,
          hash: payload.hash,
          data: payload.data,
        },
      };

    case 'uninstallPlugin':
      if (requestId === undefined) return null;
      if (typeof payload.pluginId !== 'string') return null;
      return {
        type: 'uninstallPlugin',
        sessionId,
        requestId,
        payload: { pluginId: payload.pluginId },
      };

    case 'installScript':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.name !== 'string' ||
        typeof payload.hash !== 'string' ||
        typeof payload.source !== 'string'
      )
        return null;
      return {
        type: 'installScript',
        sessionId,
        requestId,
        payload: {
          pluginId: payload.pluginId,
          name: payload.name,
          hash: payload.hash,
          source: payload.source,
        },
      };

    case 'removeScript':
      if (requestId === undefined) return null;
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.name !== 'string'
      )
        return null;
      return {
        type: 'removeScript',
        sessionId,
        requestId,
        payload: { pluginId: payload.pluginId, name: payload.name },
      };

    case 'listPlugins':
      if (requestId === undefined) return null;
      return {
        type: 'listPlugins',
        sessionId,
        requestId,
        payload:
          typeof payload.verbose === 'boolean'
            ? { verbose: payload.verbose }
            : {},
      };

    case 'invokeAction':
      if (
        typeof payload.pluginId !== 'string' ||
        typeof payload.name !== 'string' ||
        !isRecord(payload.payload)
      )
        return null;
      return {
        type: 'invokeAction',
        sessionId,
        ...(requestId !== undefined ? { requestId } : {}),
        payload: {
          pluginId: payload.pluginId,
          name: payload.name,
          payload: payload.payload,
        },
      };

    case 'startPlaytest':
      if (requestId === undefined) return null;
      if (
        (payload.mode !== 'play' && payload.mode !== 'run') ||
        typeof payload.playtestId !== 'string' ||
        typeof payload.bridgePort !== 'number' ||
        typeof payload.instanceId !== 'string'
      )
        return null;
      return {
        type: 'startPlaytest',
        sessionId,
        requestId,
        payload: {
          mode: payload.mode,
          playtestId: payload.playtestId,
          bridgePort: payload.bridgePort,
          instanceId: payload.instanceId,
          ...(typeof payload.players === 'number'
            ? { players: payload.players }
            : {}),
          ...(isStringArray(payload.plugins)
            ? { plugins: payload.plugins }
            : {}),
          ...(isPlaytestBridge(payload.bridge)
            ? { bridge: payload.bridge }
            : {}),
        },
      };

    case 'error':
      if (
        typeof payload.code !== 'string' ||
        typeof payload.message !== 'string'
      )
        return null;
      return {
        type: 'error',
        sessionId,
        ...(requestId !== undefined ? { requestId } : {}),
        payload: {
          code: payload.code as ErrorCode,
          message: payload.message,
          details: payload.details,
        },
      };

    default:
      return null;
  }
}

function isPlaytestBridge(value: unknown): value is PlaytestBridgePayload {
  if (typeof value !== 'object' || value === null) return false;
  const bridge = value as Record<string, unknown>;
  return (
    isStringArray(bridge.precompiled) &&
    (bridge.client === undefined || typeof bridge.client === 'boolean')
  );
}
