/**
 * Unit tests for BridgeConnection -- validates role detection, connection
 * lifecycle, session listing, resolution, waiting, and event forwarding.
 */

import { describe, it, expect, afterEach, vi } from 'vitest';
import { WebSocket } from 'ws';
import { BridgeConnection } from './bridge-connection.js';
import { SessionNotFoundError, ContextNotFoundError } from './types.js';
import type { BridgeSession } from './bridge-session.js';
import type { HostBuild } from './internal/host-build.js';

const hostBuildOverride = vi.hoisted(() => ({
  value: undefined as HostBuild | undefined,
}));

vi.mock('./internal/host-build.js', async (importOriginal) => {
  const actual = await importOriginal<
    typeof import('./internal/host-build.js')
  >();
  return {
    ...actual,
    getHostBuildAsync: async () =>
      hostBuildOverride.value ?? actual.getHostBuildAsync(),
  };
});

function connectPlugin(port: number): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://localhost:${port}/plugin`);
    ws.on('open', () => resolve(ws));
    ws.on('error', reject);
  });
}

async function performRegisterHandshake(
  port: number,
  sessionId: string,
  options?: {
    instanceId?: string;
    placeName?: string;
    state?: string;
    context?: string;
    playerName?: string;
    capabilities?: string[];
  }
): Promise<{ ws: WebSocket }> {
  const ws = await connectPlugin(port);

  ws.send(
    JSON.stringify({
      type: 'register',
      sessionId,
      payload: {
        pluginVersion: '1.0.0',
        instanceId: options?.instanceId ?? 'inst-1',
        placeName: options?.placeName ?? 'TestPlace',
        state: options?.state ?? 'Edit',
        context: options?.context,
        playerName: options?.playerName,
        capabilities: options?.capabilities ?? ['invokeAction', 'listPlugins'],
      },
    })
  );

  // Allow the host to process the register message
  await new Promise((r) => setTimeout(r, 20));
  return { ws };
}

describe('BridgeConnection', () => {
  const openClients: WebSocket[] = [];
  const connections: BridgeConnection[] = [];

  afterEach(async () => {
    for (const ws of openClients) {
      if (
        ws.readyState === WebSocket.OPEN ||
        ws.readyState === WebSocket.CONNECTING
      ) {
        ws.close();
      }
    }
    openClients.length = 0;

    for (const conn of [...connections].reverse()) {
      await conn.disconnectAsync();
    }
    connections.length = 0;
  });

  describe('connectAsync', () => {
    it('becomes host on unused ephemeral port', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      expect(conn.role).toBe('host');
      expect(conn.isConnected).toBe(true);
      expect(conn.port).toBeGreaterThan(0);
    });

    it('accepts plugin connections as host', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-1');
      openClients.push(ws);

      await new Promise((r) => setTimeout(r, 50));

      expect(conn.listSessions()).toHaveLength(1);
    });

    it('a client trusts a host of its own build', async () => {
      const host = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
        local: true,
      });
      connections.push(host);

      const client = await BridgeConnection.connectAsync({
        port: host.port,
        local: true,
      });
      connections.push(client);

      expect(client.role).toBe('client');
      expect(client.staleHost).toBeUndefined();
      expect((client as any)._client.hostInfo).toMatchObject({
        build: expect.stringMatching(/^[0-9a-f]{12}$/),
        packagePath: expect.any(String),
        cwd: process.cwd(),
        pid: process.pid,
        clients: 1,
        pendingRelays: 0,
      });
    });

    it('a host that cannot read its build still reports itself, and is only warned about', async () => {
      hostBuildOverride.value = { version: '0.24.0' };
      try {
        const host = await BridgeConnection.connectAsync({
          port: 0,
          keepAlive: true,
          local: true,
        });
        connections.push(host);

        const client = await BridgeConnection.connectAsync({
          port: host.port,
          local: true,
        });
        connections.push(client);

        const hostInfo = (client as any)._client.hostInfo;
        expect(hostInfo).toMatchObject({
          version: '0.24.0',
          pid: process.pid,
          argv: expect.any(Array),
        });
        expect(hostInfo.build).toBeUndefined();
        expect(client.role).toBe('client');
        expect(client.staleHost).toMatchObject({ replaced: false });
        expect(client.staleHost?.message).toBe(
          'A bridge host from another studio-bridge is running, so some commands may not work.'
        );
        expect(client.staleHost?.fix).toMatch(
          /^Stop it \(pid \d+\), then run the command again\.$/
        );
      } finally {
        hostBuildOverride.value = undefined;
      }
    });
  });

  describe('disconnectAsync', () => {
    it('sets isConnected to false', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      expect(conn.isConnected).toBe(true);

      await conn.disconnectAsync();
      connections.length = 0;

      expect(conn.isConnected).toBe(false);
    });

    it('is idempotent', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });

      await conn.disconnectAsync();
      await conn.disconnectAsync();

      expect(conn.isConnected).toBe(false);
    });

    it('cleans up host resources', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-1');
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      expect(conn.listSessions()).toHaveLength(1);

      await conn.disconnectAsync();
      connections.length = 0;

      expect(conn.isConnected).toBe(false);
      expect(conn.listSessions()).toEqual([]);
    });
  });

  describe('listSessions', () => {
    it('returns empty list when no plugins connected', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      expect(conn.listSessions()).toEqual([]);
    });

    it('returns sessions from connected plugins', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'session-a',
        {
          instanceId: 'inst-A',
          placeName: 'PlaceA',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'session-b',
        {
          instanceId: 'inst-B',
          placeName: 'PlaceB',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 50));

      const sessions = conn.listSessions();
      expect(sessions).toHaveLength(2);
      expect(sessions.map((s) => s.sessionId).sort()).toEqual([
        'session-a',
        'session-b',
      ]);
    });

    it('removes session when plugin disconnects', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-dc');
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      expect(conn.listSessions()).toHaveLength(1);

      ws.close();
      await new Promise((r) => setTimeout(r, 100));

      expect(conn.listSessions()).toHaveLength(0);
    });
  });

  describe('listInstances', () => {
    it('returns empty list when no plugins connected', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      expect(conn.listInstances()).toEqual([]);
    });

    it('groups sessions by instanceId', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      // Two sessions from the same instance (edit + server contexts)
      // Context is derived from state: 'Edit' -> 'edit', 'Server' -> 'server'
      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'session-edit',
        {
          instanceId: 'inst-A',
          placeName: 'PlaceA',
          state: 'Edit',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'session-server',
        {
          instanceId: 'inst-A',
          placeName: 'PlaceA',
          state: 'Server',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 50));

      const instances = conn.listInstances();
      expect(instances).toHaveLength(1);
      expect(instances[0].instanceId).toBe('inst-A');
      expect(instances[0].contexts.sort()).toEqual(['edit', 'server']);
    });

    it('separates different instances', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'session-1',
        {
          instanceId: 'inst-A',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'session-2',
        {
          instanceId: 'inst-B',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 50));

      const instances = conn.listInstances();
      expect(instances).toHaveLength(2);
      expect(instances.map((i) => i.instanceId).sort()).toEqual([
        'inst-A',
        'inst-B',
      ]);
    });
  });

  describe('getSession', () => {
    it('returns a BridgeSession for a known session', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-x', {
        instanceId: 'inst-1',
        placeName: 'TestPlace',
      });
      openClients.push(ws);

      await new Promise((r) => setTimeout(r, 50));

      const session = conn.getSession('session-x');
      expect(session).toBeDefined();
      expect(session!.info.sessionId).toBe('session-x');
    });

    it('returns undefined for unknown session', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      expect(conn.getSession('nonexistent')).toBeUndefined();
    });

    it('returns undefined after plugin disconnects', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-gone');
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      expect(conn.getSession('session-gone')).toBeDefined();

      ws.close();
      await new Promise((r) => setTimeout(r, 100));

      expect(conn.getSession('session-gone')).toBeUndefined();
    });
  });

  describe('resolveSession', () => {
    it('throws "No sessions connected" when no sessions exist', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      // resolveSession waits up to 5s for a plugin to connect when acting as
      // host with no sessions, so we need a longer test timeout
      await expect(conn.resolveSessionAsync()).rejects.toThrow(
        SessionNotFoundError
      );
      await expect(conn.resolveSessionAsync()).rejects.toThrow(
        'No Studio is connected to studio-bridge.'
      );
    }, 15_000);

    it('returns the only session automatically', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'only-session', {
        instanceId: 'inst-1',
      });
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      const session = await conn.resolveSessionAsync();
      expect(session.info.sessionId).toBe('only-session');
    });

    it('throws with instance list when multiple instances exist', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'session-1',
        {
          instanceId: 'inst-A',
          placeName: 'PlaceA',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'session-2',
        {
          instanceId: 'inst-B',
          placeName: 'PlaceB',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 50));

      await expect(conn.resolveSessionAsync()).rejects.toThrow(
        SessionNotFoundError
      );
      await expect(conn.resolveSessionAsync()).rejects.toThrow(
        'Several Studios are connected, so this needs a --target.'
      );
    });

    it('returns specific session by sessionId', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-abc', {
        instanceId: 'inst-1',
      });
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      const session = await conn.resolveSessionAsync('session-abc');
      expect(session.info.sessionId).toBe('session-abc');
    });

    it('throws SessionNotFoundError for unknown sessionId', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      await expect(conn.resolveSessionAsync('nonexistent')).rejects.toThrow(
        SessionNotFoundError
      );
      await expect(conn.resolveSessionAsync('nonexistent')).rejects.toThrow(
        "No connected Studio matches --target 'nonexistent'."
      );
    });

    it('returns Edit context by default when multiple contexts exist', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      // Simulate Play mode: edit + server + client contexts
      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'edit-session',
        {
          instanceId: 'inst-1',
          state: 'Edit',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'server-session',
        {
          instanceId: 'inst-1',
          state: 'Server',
        }
      );
      openClients.push(ws2);

      const { ws: ws3 } = await performRegisterHandshake(
        conn.port,
        'client-session',
        {
          instanceId: 'inst-1',
          state: 'Client',
        }
      );
      openClients.push(ws3);

      await new Promise((r) => setTimeout(r, 50));

      // Should return the Edit context by default
      const session = await conn.resolveSessionAsync();
      expect(session.info.sessionId).toBe('edit-session');
      expect(session.context).toBe('edit');
    });

    it('returns specific context when requested', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws: ws1 } = await performRegisterHandshake(conn.port, 'edit-s', {
        instanceId: 'inst-1',
        state: 'Edit',
      });
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'server-s',
        {
          instanceId: 'inst-1',
          state: 'Server',
        }
      );
      openClients.push(ws2);

      const { ws: ws3 } = await performRegisterHandshake(
        conn.port,
        'client-s',
        {
          instanceId: 'inst-1',
          state: 'Client',
        }
      );
      openClients.push(ws3);

      await new Promise((r) => setTimeout(r, 50));

      const serverSession = await conn.resolveSessionAsync(undefined, 'server');
      expect(serverSession.info.sessionId).toBe('server-s');
      expect(serverSession.context).toBe('server');

      const clientSession = await conn.resolveSessionAsync(undefined, 'client');
      expect(clientSession.info.sessionId).toBe('client-s');
      expect(clientSession.context).toBe('client');
    });

    it('throws ContextNotFoundError for unavailable context', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      // Only edit context connected
      const { ws } = await performRegisterHandshake(conn.port, 'edit-only', {
        instanceId: 'inst-1',
        state: 'Edit',
      });
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      await expect(
        conn.resolveSessionAsync(undefined, 'server')
      ).rejects.toThrow(ContextNotFoundError);
    });

    it('resolves by instanceId', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'session-A',
        {
          instanceId: 'inst-A',
          placeName: 'PlaceA',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'session-B',
        {
          instanceId: 'inst-B',
          placeName: 'PlaceB',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 50));

      const session = await conn.resolveSessionAsync(
        undefined,
        undefined,
        'inst-B'
      );
      expect(session.info.sessionId).toBe('session-B');
    });

    it('resolves by instanceId and context', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws: ws1 } = await performRegisterHandshake(conn.port, 'edit-s', {
        instanceId: 'inst-1',
        state: 'Edit',
      });
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'server-s',
        {
          instanceId: 'inst-1',
          state: 'Server',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 50));

      const session = await conn.resolveSessionAsync(
        undefined,
        'server',
        'inst-1'
      );
      expect(session.info.sessionId).toBe('server-s');
    });

    it('throws SessionNotFoundError for unknown instanceId', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-1', {
        instanceId: 'inst-1',
      });
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      await expect(
        conn.resolveSessionAsync(undefined, undefined, 'nonexistent-inst')
      ).rejects.toThrow(SessionNotFoundError);
    });
  });

  describe('target matching', () => {
    async function connectPlaytestAsync(): Promise<BridgeConnection> {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const plugins: Array<[string, string, string, string]> = [
        ['test-place-3f9a-edit', 'test-place-3f9a', 'edit', 'test-place.rbxl'],
        ['test-place-3f9a-server', 'test-place-3f9a', 'server', 'Game'],
        ['test-place-3f9a-client', 'test-place-3f9a', 'client', 'Game'],
        ['other-map-77c1-edit', 'other-map-77c1', 'edit', 'Other Map'],
      ];
      for (const [sessionId, instanceId, context, placeName] of plugins) {
        const { ws } = await performRegisterHandshake(conn.port, sessionId, {
          instanceId,
          context,
          placeName,
        });
        openClients.push(ws);
      }
      await new Promise((r) => setTimeout(r, 50));
      return conn;
    }

    it('resolves an instance id prefix to its edit session', async () => {
      const conn = await connectPlaytestAsync();

      const session = await conn.resolveSessionAsync('test-place');
      expect(session.info.sessionId).toBe('test-place-3f9a-edit');
    });

    it('applies --context within the targeted instance', async () => {
      const conn = await connectPlaytestAsync();

      const session = await conn.resolveSessionAsync(
        'test-place-3f9a-edit',
        'server'
      );
      expect(session.info.sessionId).toBe('test-place-3f9a-server');
    });

    it('refuses a prefix that matches several instances', async () => {
      const conn = await connectPlaytestAsync();
      const { ws } = await performRegisterHandshake(
        conn.port,
        'test-place-b2c4-edit',
        { instanceId: 'test-place-b2c4', context: 'edit' }
      );
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      await expect(conn.resolveSessionAsync('test-place')).rejects.toThrow(
        "--target 'test-place' matches several Studios."
      );
      await expect(conn.resolveSessionAsync('missing')).rejects.toThrow(
        SessionNotFoundError
      );
    });

    it('resolves a prefix that matches one session to that session', async () => {
      const conn = await connectPlaytestAsync();

      const session = await conn.resolveSessionAsync('test-place-3f9a-ser');
      expect(session.info.sessionId).toBe('test-place-3f9a-server');
    });

    it('refuses --context when a multiplayer test has several clients', async () => {
      const conn = await connectPlaytestAsync();
      const { ws } = await performRegisterHandshake(
        conn.port,
        'test-place-3f9a-client-player2',
        {
          instanceId: 'test-place-3f9a',
          context: 'client',
          playerName: 'Player2',
        }
      );
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      await expect(
        conn.resolveSessionAsync('test-place', 'client')
      ).rejects.toThrow(/several client sessions/);
      await expect(
        conn.resolveSessionAsync('test-place-3f9a-cl')
      ).rejects.toThrow(/'test-place-3f9a-cl' matches several sessions/);
      const session = await conn.resolveSessionAsync(
        'test-place-3f9a-client-player2',
        'client'
      );
      expect(session.info.playerName).toBe('Player2');
    });

    it('filters listed sessions by target and context', async () => {
      const conn = await connectPlaytestAsync();

      expect(conn.findSessions('test-place').map((s) => s.sessionId)).toEqual([
        'test-place-3f9a-edit',
        'test-place-3f9a-server',
        'test-place-3f9a-client',
      ]);
      expect(
        conn.findSessions(undefined, 'edit').map((s) => s.sessionId)
      ).toEqual(['test-place-3f9a-edit', 'other-map-77c1-edit']);
      expect(
        conn.findSessions('other-map-77c1-edit').map((s) => s.sessionId)
      ).toEqual(['other-map-77c1-edit']);
    });

    it('reports a running playtest as the state of its instance', async () => {
      const conn = await connectPlaytestAsync();

      const byId = new Map(conn.listSessions().map((s) => [s.sessionId, s]));
      expect(byId.get('test-place-3f9a-edit')?.state).toBe('Play');
      expect(byId.get('test-place-3f9a-server')?.placeName).toBe(
        'test-place.rbxl'
      );
      expect(byId.get('other-map-77c1-edit')?.state).toBe('Edit');
    });
  });

  describe('waitForSession', () => {
    it('resolves immediately when sessions already exist', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(
        conn.port,
        'existing-session',
        {
          instanceId: 'inst-1',
        }
      );
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      const session = await conn.waitForSessionAsync();
      expect(session.info.sessionId).toBe('existing-session');
    });

    it('resolves when a plugin connects', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      // Start waiting before plugin connects
      const waitPromise = conn.waitForSessionAsync(5000);

      // Connect plugin after a short delay
      setTimeout(async () => {
        const { ws } = await performRegisterHandshake(
          conn.port,
          'late-session',
          {
            instanceId: 'inst-1',
          }
        );
        openClients.push(ws);
      }, 100);

      const session = await waitPromise;
      expect(session.info.sessionId).toBe('late-session');
    });

    it('rejects after timeout with no plugin', async () => {
      vi.useFakeTimers();

      try {
        const conn = await BridgeConnection.connectAsync({
          port: 0,
          keepAlive: true,
        });
        connections.push(conn);

        const waitPromise = conn.waitForSessionAsync(500);

        // Advance past the timeout
        vi.advanceTimersByTime(600);

        await expect(waitPromise).rejects.toThrow(
          'No Studio connected within 0.5s.'
        );
      } finally {
        vi.useRealTimers();
      }
    });
  });

  describe('waitForSessionsToSettleAsync', () => {
    it('returns when no plugin appears within firstSessionTimeout', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const start = Date.now();
      await conn.waitForSessionsToSettleAsync({
        firstSessionTimeout: 150,
        settleMs: 100,
        maxMs: 1000,
      });
      const elapsed = Date.now() - start;

      // Should resolve once firstSessionTimeout elapses with no plugin,
      // not wait the full settleMs window.
      expect(elapsed).toBeGreaterThanOrEqual(140);
      expect(elapsed).toBeLessThan(400);
      expect(conn.listSessions()).toHaveLength(0);
    });

    it('settles after settleMs of quiet time when one plugin connects', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      let pluginConnectedAt = 0;
      conn.once('session-connected', () => {
        pluginConnectedAt = Date.now();
      });

      // Schedule a single plugin to connect mid-settle.
      setTimeout(async () => {
        const { ws } = await performRegisterHandshake(
          conn.port,
          'lone-session'
        );
        openClients.push(ws);
      }, 50);

      await conn.waitForSessionsToSettleAsync({
        firstSessionTimeout: 2000,
        settleMs: 200,
        maxMs: 5000,
      });
      const finishedAt = Date.now();

      expect(pluginConnectedAt).toBeGreaterThan(0);
      // settle should have waited at least settleMs after plugin connected.
      expect(finishedAt - pluginConnectedAt).toBeGreaterThanOrEqual(180);
      expect(conn.listSessions()).toHaveLength(1);
    });

    it('resets settle timer when a second plugin connects within window', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const connectTimes: number[] = [];
      conn.on('session-connected', () => {
        connectTimes.push(Date.now());
      });

      setTimeout(async () => {
        const { ws } = await performRegisterHandshake(conn.port, 'first');
        openClients.push(ws);
      }, 50);
      // Second plugin within settleMs (200) of the first → resets timer.
      setTimeout(async () => {
        const { ws } = await performRegisterHandshake(conn.port, 'second');
        openClients.push(ws);
      }, 180);

      await conn.waitForSessionsToSettleAsync({
        firstSessionTimeout: 2000,
        settleMs: 200,
        maxMs: 5000,
      });
      const finishedAt = Date.now();

      expect(connectTimes).toHaveLength(2);
      // Settle should have waited at least settleMs after the SECOND plugin.
      const lastConnectAt = connectTimes[1];
      expect(finishedAt - lastConnectAt).toBeGreaterThanOrEqual(180);
      expect(conn.listSessions()).toHaveLength(2);
    });

    it('caps wait at maxMs when sessions stream continuously', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      let firstConnectedAt = 0;
      conn.once('session-connected', () => {
        firstConnectedAt = Date.now();
      });

      // Stream plugins every 80ms (well within settleMs=200) so the settle
      // timer would never fire on its own — only maxMs can stop it.
      const streamTimers: ReturnType<typeof setTimeout>[] = [];
      for (let i = 0; i < 8; i++) {
        const t = setTimeout(async () => {
          try {
            const { ws } = await performRegisterHandshake(
              conn.port,
              `stream-${i}`
            );
            openClients.push(ws);
          } catch {
            // Connection may close while streaming — fine.
          }
        }, 50 + i * 80);
        streamTimers.push(t);
      }

      try {
        await conn.waitForSessionsToSettleAsync({
          firstSessionTimeout: 2000,
          settleMs: 200,
          maxMs: 300,
        });
        const finishedAt = Date.now();

        expect(firstConnectedAt).toBeGreaterThan(0);
        // Should hit maxMs cap (~300ms) rather than wait for settleMs quiet.
        expect(finishedAt - firstConnectedAt).toBeLessThan(450);
        expect(finishedAt - firstConnectedAt).toBeGreaterThanOrEqual(280);
      } finally {
        for (const t of streamTimers) clearTimeout(t);
      }
    });

    it('returns immediately when role is client', async () => {
      const host = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(host);

      const client = await BridgeConnection.connectAsync({
        port: host.port,
        keepAlive: true,
        local: true,
      });
      connections.push(client);

      expect(client.role).toBe('client');

      const start = Date.now();
      await client.waitForSessionsToSettleAsync({
        firstSessionTimeout: 5000,
        settleMs: 1000,
        maxMs: 10_000,
      });
      const elapsed = Date.now() - start;

      // Should bail at the role check, not wait on any timer.
      expect(elapsed).toBeLessThan(50);
    });
  });

  describe('events', () => {
    it('emits session-connected when plugin registers', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const connectedPromise = new Promise<BridgeSession>((resolve) => {
        conn.on('session-connected', resolve);
      });

      const { ws } = await performRegisterHandshake(conn.port, 'session-evt', {
        instanceId: 'inst-1',
      });
      openClients.push(ws);

      const session = await connectedPromise;
      expect(session.info.sessionId).toBe('session-evt');
    });

    it('emits session-disconnected when plugin closes', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-dc', {
        instanceId: 'inst-1',
      });
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      const disconnectedPromise = new Promise<string>((resolve) => {
        conn.on('session-disconnected', resolve);
      });

      ws.close();

      const sessionId = await disconnectedPromise;
      expect(sessionId).toBe('session-dc');
    });

    it('emits instance-connected for first session of an instance', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const instancePromise = new Promise<{ instanceId: string }>((resolve) => {
        conn.on('instance-connected', (instance) => {
          resolve(instance);
        });
      });

      const { ws } = await performRegisterHandshake(conn.port, 'session-1', {
        instanceId: 'inst-new',
        placeName: 'NewPlace',
      });
      openClients.push(ws);

      const instance = await instancePromise;
      expect(instance.instanceId).toBe('inst-new');
    });

    it('emits instance-disconnected when last session of an instance disconnects', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const { ws } = await performRegisterHandshake(conn.port, 'session-last', {
        instanceId: 'inst-only',
      });
      openClients.push(ws);
      await new Promise((r) => setTimeout(r, 50));

      const instanceDisconnectedPromise = new Promise<string>((resolve) => {
        conn.on('instance-disconnected', resolve);
      });

      ws.close();

      const instanceId = await instanceDisconnectedPromise;
      expect(instanceId).toBe('inst-only');
    });

    it('does not emit instance-disconnected when other contexts remain', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      // Connect edit and server contexts for the same instance
      const { ws: wsEdit } = await performRegisterHandshake(
        conn.port,
        'edit-ctx',
        {
          instanceId: 'inst-play',
          state: 'Edit',
        }
      );
      openClients.push(wsEdit);

      const { ws: wsServer } = await performRegisterHandshake(
        conn.port,
        'server-ctx',
        {
          instanceId: 'inst-play',
          state: 'Server',
        }
      );
      openClients.push(wsServer);

      await new Promise((r) => setTimeout(r, 50));

      let instanceDisconnectedFired = false;
      conn.on('instance-disconnected', () => {
        instanceDisconnectedFired = true;
      });

      // Disconnect only the server context
      const sessionDisconnectedPromise = new Promise<string>((resolve) => {
        conn.on('session-disconnected', resolve);
      });

      wsServer.close();
      await sessionDisconnectedPromise;

      // Wait a bit more to ensure no stray event
      await new Promise((r) => setTimeout(r, 50));

      // instance-disconnected should NOT have fired (edit context still connected)
      expect(instanceDisconnectedFired).toBe(false);
      expect(conn.listInstances()).toHaveLength(1);
    });

    it('fires multiple session-connected events for multiple plugins', async () => {
      const conn = await BridgeConnection.connectAsync({
        port: 0,
        keepAlive: true,
      });
      connections.push(conn);

      const connectedIds: string[] = [];
      conn.on('session-connected', (session: BridgeSession) => {
        connectedIds.push(session.info.sessionId);
      });

      const { ws: ws1 } = await performRegisterHandshake(
        conn.port,
        'session-1',
        {
          instanceId: 'inst-1',
        }
      );
      openClients.push(ws1);

      const { ws: ws2 } = await performRegisterHandshake(
        conn.port,
        'session-2',
        {
          instanceId: 'inst-2',
        }
      );
      openClients.push(ws2);

      await new Promise((r) => setTimeout(r, 100));

      expect(connectedIds.sort()).toEqual(['session-1', 'session-2']);
    });
  });
});
