/**
 * Envelope protocol for client-to-host communication. When a bridge client
 * needs to send an action to a plugin session, it wraps the action in a
 * HostEnvelope and sends it to the host. The host unwraps the envelope,
 * forwards the action to the plugin, wraps the response in a HostResponse,
 * and sends it back to the client.
 */

import { z } from 'zod';
import type {
  ServerMessage,
  PluginMessage,
} from '../../server/web-socket-protocol.js';
import type { SessionInfo, SessionContext, InstanceInfo } from '../types.js';

/**
 * Raised when the host-client protocol changes, so a client can tell it is
 * relaying through an older host. Hosts before this field have none.
 */
export const HOST_PROTOCOL_VERSION = 4;

export interface HostEnvelope {
  type: 'host-envelope';
  requestId: string;
  targetSessionId: string;
  action: ServerMessage;
  timeoutMs?: number;
}

export interface ListSessionsRequest {
  type: 'list-sessions';
  requestId: string;
}

export interface ListInstancesRequest {
  type: 'list-instances';
  requestId: string;
}

export interface HostResponse {
  type: 'host-response';
  requestId: string;
  result: PluginMessage;
}

export interface ListSessionsResponse {
  type: 'list-sessions-response';
  requestId: string;
  sessions: SessionInfo[];
  /** Absent from hosts older than HOST_PROTOCOL_VERSION 2. */
  protocolVersion?: number;
  host?: HostInfo;
}

/** What a host says about itself, so a client can tell it is stale. */
export interface HostInfo {
  version: string;
  build?: string;
  packagePath?: string;
  cwd?: string;
  pid: number;
  argv: string[];
  clients: number;
  pendingRelays: number;
  uptimeMs?: number;
  autoStarted?: boolean;
  idleTimeoutMs?: number;
  logPath?: string;
}

export interface ListInstancesResponse {
  type: 'list-instances-response';
  requestId: string;
  instances: InstanceInfo[];
}

export interface SessionEvent {
  type: 'session-event';
  event: 'connected' | 'disconnected' | 'state-changed';
  session?: SessionInfo;
  sessionId: string;
  context: SessionContext;
  instanceId: string;
}

export interface HostTransferNotice {
  type: 'host-transfer';
}

export type HostProtocolMessage =
  | HostEnvelope
  | ListSessionsRequest
  | ListInstancesRequest
  | HostResponse
  | ListSessionsResponse
  | ListInstancesResponse
  | SessionEvent
  | HostTransferNotice;

// --- Runtime validation schemas ---
//
// `ServerMessageSchema` is the load-bearing one: it validates the `action`
// payload that /client connections forward to plugins. Without it, a buggy
// or hostile CLI client could ship malformed actions and crash the plugin.
// Payloads keep fields they don't list, so a newer client's options reach
// the plugin through an older host instead of being silently dropped.
// Container fields like `result`, `sessions`, `instances`, and `session` are
// validated only as objects/arrays — their interior shapes flow through to
// callers that already know how to handle the typed contracts.

const ErrorCodeSchema = z.enum([
  'UNKNOWN_REQUEST',
  'INVALID_PAYLOAD',
  'TIMEOUT',
  'CAPABILITY_NOT_SUPPORTED',
  'INSTANCE_NOT_FOUND',
  'PROPERTY_NOT_FOUND',
  'SCREENSHOT_FAILED',
  'SCRIPT_LOAD_ERROR',
  'SCRIPT_RUNTIME_ERROR',
  'SCRIPT_TIMEOUT',
  'RESULT_TOO_LARGE',
  'BUSY',
  'SESSION_MISMATCH',
  'INTERNAL_ERROR',
]);

const ServerMessageSchema = z.discriminatedUnion('type', [
  z.object({
    type: z.literal('shutdown'),
    sessionId: z.string(),
    payload: z.object({}).loose(),
  }),
  z.object({
    type: z.literal('installPlugin'),
    sessionId: z.string(),
    requestId: z.string(),
    payload: z
      .object({ pluginId: z.string(), hash: z.string(), data: z.string() })
      .loose(),
  }),
  z.object({
    type: z.literal('uninstallPlugin'),
    sessionId: z.string(),
    requestId: z.string(),
    payload: z.object({ pluginId: z.string() }).loose(),
  }),
  z.object({
    type: z.literal('installScript'),
    sessionId: z.string(),
    requestId: z.string(),
    payload: z
      .object({
        pluginId: z.string(),
        name: z.string(),
        hash: z.string(),
        source: z.string(),
      })
      .loose(),
  }),
  z.object({
    type: z.literal('removeScript'),
    sessionId: z.string(),
    requestId: z.string(),
    payload: z.object({ pluginId: z.string(), name: z.string() }).loose(),
  }),
  z.object({
    type: z.literal('listPlugins'),
    sessionId: z.string(),
    requestId: z.string(),
    payload: z.object({ verbose: z.boolean().optional() }).loose(),
  }),
  z.object({
    type: z.literal('invokeAction'),
    sessionId: z.string(),
    requestId: z.string().optional(),
    payload: z
      .object({
        pluginId: z.string(),
        name: z.string(),
        payload: z.object({}).loose(),
      })
      .loose(),
  }),
  z.object({
    type: z.literal('startPlaytest'),
    sessionId: z.string(),
    requestId: z.string(),
    payload: z
      .object({
        mode: z.enum(['play', 'run']),
        playtestId: z.string(),
        bridgePort: z.number(),
        instanceId: z.string(),
        players: z.number().int().min(1).optional(),
        plugins: z.array(z.string()).optional(),
        bridge: z
          .object({
            precompiled: z.array(z.string()),
            client: z.boolean().optional(),
          })
          .optional(),
      })
      .loose(),
  }),
  z.object({
    type: z.literal('error'),
    sessionId: z.string(),
    requestId: z.string().optional(),
    payload: z
      .object({
        code: ErrorCodeSchema,
        message: z.string(),
        details: z.unknown().optional(),
      })
      .loose(),
  }),
]);

const LooseObjectSchema = z.record(z.string(), z.unknown());

const HostProtocolMessageSchema = z.discriminatedUnion('type', [
  z.object({
    type: z.literal('host-envelope'),
    requestId: z.string(),
    targetSessionId: z.string(),
    action: ServerMessageSchema,
    timeoutMs: z.number().optional(),
  }),
  z.object({
    type: z.literal('list-sessions'),
    requestId: z.string(),
  }),
  z.object({
    type: z.literal('list-instances'),
    requestId: z.string(),
  }),
  z.object({
    type: z.literal('host-response'),
    requestId: z.string(),
    result: LooseObjectSchema,
  }),
  z.object({
    type: z.literal('list-sessions-response'),
    requestId: z.string(),
    sessions: z.array(LooseObjectSchema),
    protocolVersion: z.number().optional(),
    host: z
      .object({
        version: z.string(),
        build: z.string().optional(),
        packagePath: z.string().optional(),
        cwd: z.string().optional(),
        pid: z.number(),
        argv: z.array(z.string()),
        clients: z.number(),
        pendingRelays: z.number(),
      })
      .loose()
      .optional(),
  }),
  z.object({
    type: z.literal('list-instances-response'),
    requestId: z.string(),
    instances: z.array(LooseObjectSchema),
  }),
  z.object({
    type: z.literal('session-event'),
    event: z.enum(['connected', 'disconnected', 'state-changed']),
    session: LooseObjectSchema.optional(),
    sessionId: z.string(),
    context: z.enum(['edit', 'client', 'server']),
    instanceId: z.string(),
  }),
  z.object({
    type: z.literal('host-transfer'),
  }),
]);

/**
 * Encode a host protocol message to a JSON string.
 */
export function encodeHostMessage(msg: HostProtocolMessage): string {
  return JSON.stringify(msg);
}

/**
 * Decode a host protocol message from a JSON string.
 * Returns null if the message is malformed or has an unknown type.
 */
export function decodeHostMessage(raw: string): HostProtocolMessage | null {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return null;
  }

  const result = HostProtocolMessageSchema.safeParse(parsed);
  if (!result.success) {
    return null;
  }
  return result.data as HostProtocolMessage;
}
