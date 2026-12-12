import { beforeEach, describe, it, expect, vi } from 'vitest';
import {
  ACTIONS_PLUGIN_ID,
  ensureActionsPluginAsync,
  warnIfActionOutdatedAsync,
  type ActionManifestStore,
  type ActionsPluginBuild,
  type ActionsPluginHost,
} from './actions-plugin.js';
import type { ActionManifest } from './actions-plugin-manifest.js';
import {
  clearWarnings,
  getWarnings,
  setJsonOutput,
} from '../messages/warn-user.js';

const build: ActionsPluginBuild = {
  pluginId: ACTIONS_PLUGIN_ID,
  hash: 'new-build',
  data: Buffer.from('rbxm'),
  actions: {
    findInstances: { command: 'explorer find', hash: 'find-v2' },
    queryState: { command: 'process info', hash: 'state-v1' },
  },
};

function createHost(installedHash?: string): ActionsPluginHost & {
  installPluginAsync: ReturnType<typeof vi.fn>;
} {
  return {
    listPluginsAsync: vi.fn(async () =>
      installedHash === undefined
        ? []
        : [
            {
              pluginId: ACTIONS_PLUGIN_ID,
              hash: installedHash,
              definitions: [],
              scripts: [],
            },
          ]
    ),
    installPluginAsync: vi.fn(async (pluginId: string, hash: string) => ({
      pluginId,
      hash,
      skipped: false,
    })),
  };
}

function createStore(
  known: Record<string, ActionManifest> = {}
): ActionManifestStore & { written: Record<string, ActionManifest> } {
  const written: Record<string, ActionManifest> = { ...known };
  return {
    written,
    readAsync: async (hash) => written[hash],
    writeAsync: async (hash, manifest) => {
      written[hash] = manifest;
    },
  };
}

const loadBuildAsync = async () => build;

describe('ensureActionsPluginAsync', () => {
  it('installs the build into an Edit session that has none', async () => {
    const host = createHost();

    const running = await ensureActionsPluginAsync(host, 'edit', {
      loadBuildAsync,
      manifests: createStore(),
    });

    expect(running).toBe('new-build');
    expect(host.installPluginAsync).toHaveBeenCalledWith(
      ACTIONS_PLUGIN_ID,
      'new-build',
      build.data
    );
  });

  it('replaces another build in an Edit session', async () => {
    const host = createHost('old-build');

    await ensureActionsPluginAsync(host, 'edit', {
      loadBuildAsync,
      manifests: createStore(),
    });

    expect(host.installPluginAsync).toHaveBeenCalledTimes(1);
  });

  it('sends nothing to a session that runs the same build', async () => {
    const host = createHost('new-build');

    await ensureActionsPluginAsync(host, 'edit', {
      loadBuildAsync,
      manifests: createStore(),
    });

    expect(host.installPluginAsync).not.toHaveBeenCalled();
  });

  it('records the manifest of the build Edit runs, for its playtests', async () => {
    const manifests = createStore();

    await ensureActionsPluginAsync(createHost(), 'edit', {
      loadBuildAsync,
      manifests,
    });

    expect(manifests.written['new-build']).toEqual(build.actions);
  });

  it('returns the build a playtest runs without installing one', async () => {
    const host = createHost('old-build');

    const running = await ensureActionsPluginAsync(host, 'server', {
      loadBuildAsync,
      manifests: createStore(),
    });

    expect(running).toBe('old-build');
    expect(host.installPluginAsync).not.toHaveBeenCalled();
  });
});

describe('warnIfActionOutdatedAsync', () => {
  beforeEach(() => {
    clearWarnings();
    setJsonOutput(true);
  });

  it('stays quiet when the playtest runs this build', async () => {
    await warnIfActionOutdatedAsync('findInstances', 'new-build', {
      loadBuildAsync,
      manifests: createStore(),
    });

    expect(getWarnings()).toEqual([]);
  });

  it('stays quiet when the action is the same in both builds', async () => {
    const manifests = createStore({
      'old-build': {
        findInstances: { command: 'explorer find', hash: 'find-v1' },
        queryState: { command: 'process info', hash: 'state-v1' },
      },
    });

    await warnIfActionOutdatedAsync('queryState', 'old-build', {
      loadBuildAsync,
      manifests,
    });

    expect(getWarnings()).toEqual([]);
  });

  it('names the command whose action changed', async () => {
    const manifests = createStore({
      'old-build': {
        findInstances: { command: 'explorer find', hash: 'find-v1' },
      },
    });

    await warnIfActionOutdatedAsync('findInstances', 'old-build', {
      loadBuildAsync,
      manifests,
    });

    expect(getWarnings()).toEqual([
      {
        code: 'ACTION_OUTDATED',
        message: "This playtest runs an older 'explorer find' than this CLI.",
        fix: "Run 'studio-bridge playtest restart' to update it.",
      },
    ]);
  });

  it("warns when nothing records the playtest's build", async () => {
    await warnIfActionOutdatedAsync('queryState', 'unknown-build', {
      loadBuildAsync,
      manifests: createStore(),
    });

    expect(getWarnings()).toEqual([
      expect.objectContaining({
        code: 'ACTION_OUTDATED',
        message: "This playtest runs an older 'process info' than this CLI.",
      }),
    ]);
  });
});
