import * as fs from 'fs/promises';
import * as os from 'os';
import * as path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { ManagedPluginInfo } from '../../server/web-socket-protocol.js';
import { scriptNameOf, readActionReply } from './plugin-actions.js';
import { runActionHandlerAsync } from './run/run.js';
import { listActionsHandlerAsync } from './list/list.js';
import { removeActionFileHandlerAsync } from './remove/remove.js';

const PLUGIN_ID = 'my-plugin';

const GREET = {
  Name: 'Greet',
  Description: 'Says hello',
  Args: [],
  ResponseType: 'actionResult',
};

function fakeSession(plugins: ManagedPluginInfo[]) {
  return {
    context: 'edit',
    info: { placeName: 'Place1' },
    listPluginsAsync: vi.fn(async () => plugins),
    installScriptAsync: vi.fn(
      async (pluginId: string, name: string, hash: string) => {
        const plugin = plugins.find((info) => info.pluginId === pluginId)!;
        plugin.scripts = [{ name, hash }];
        plugin.definitions = [GREET];
        return { pluginId, name, hash, skipped: false };
      }
    ),
    removeScriptAsync: vi.fn(async (pluginId: string, name: string) => ({
      pluginId,
      name,
      removed: name === 'Tools',
    })),
    invokePluginActionAsync: vi.fn(async () => ({
      type: 'actionResult',
      sessionId: 'session',
      requestId: 'request',
      payload: { returnValues: ['Hello, world!', 1] },
    })),
  };
}

function plugin(overrides: Partial<ManagedPluginInfo> = {}): ManagedPluginInfo {
  return {
    pluginId: PLUGIN_ID,
    hash: 'hash',
    definitions: [],
    scripts: [],
    ...overrides,
  };
}

describe('scriptNameOf', () => {
  it('names a file after its file name without the extension', () => {
    expect(scriptNameOf(path.join('tools', 'Tools.lua'))).toBe('Tools');
    expect(scriptNameOf('Tools.luau')).toBe('Tools');
    expect(scriptNameOf('Tools')).toBe('Tools');
  });
});

describe('readActionReply', () => {
  it("reports the action's own failure in its terms", () => {
    expect(() =>
      readActionReply(PLUGIN_ID, 'Greet', {
        type: 'error',
        sessionId: 'session',
        payload: { code: 'INTERNAL_ERROR', message: 'Handler error: boom' },
      })
    ).toThrow('Greet in my-plugin failed: Handler error: boom');
  });
});

describe('runActionHandlerAsync', () => {
  let tempDir: string;

  beforeEach(async () => {
    tempDir = await fs.mkdtemp(path.join(os.tmpdir(), 'action-run-'));
    await fs.writeFile(path.join(tempDir, 'Tools.lua'), 'return 1');
  });

  afterEach(async () => {
    await fs.rm(tempDir, { recursive: true, force: true });
  });

  it('calls the one plugin with the action, sending args and inputs', async () => {
    const session = fakeSession([plugin({ definitions: [GREET] })]);

    const result = await runActionHandlerAsync(session as any, {
      name: 'Greet',
      args: ['world'],
      inputs: [Buffer.from('hi')],
    });

    expect(session.invokePluginActionAsync).toHaveBeenCalledWith(
      PLUGIN_ID,
      'Greet',
      { args: ['world'], inputs: [Buffer.from('hi').toString('base64')] },
      120_000
    );
    expect(result.returnValues).toEqual(['Hello, world!', 1]);
    expect(result.summary).toBe('Ran Greet in my-plugin.');
  });

  it('adds the file first, and sends it only when it changed', async () => {
    const session = fakeSession([plugin()]);
    const file = path.join(tempDir, 'Tools.lua');

    const first = await runActionHandlerAsync(session as any, {
      name: 'Greet',
      plugin: PLUGIN_ID,
      file,
    });
    const second = await runActionHandlerAsync(session as any, {
      name: 'Greet',
      plugin: PLUGIN_ID,
      file,
    });

    expect(session.installScriptAsync).toHaveBeenCalledTimes(1);
    expect(session.installScriptAsync).toHaveBeenCalledWith(
      PLUGIN_ID,
      'Tools',
      expect.any(String),
      'return 1',
      undefined
    );
    expect(first.file).toEqual({ name: 'Tools', status: 'added' });
    expect(second.file).toEqual({ name: 'Tools', status: 'unchanged' });
  });

  it('suggests -f when no plugin has the action', async () => {
    const session = fakeSession([plugin()]);

    await expect(
      runActionHandlerAsync(session as any, { name: 'Greet' })
    ).rejects.toThrow('No managed plugin in Place1 has an action named Greet.');
  });

  it("refuses a handler that isn't an action", async () => {
    const session = fakeSession([
      plugin({ definitions: [{ ...GREET, ResponseType: 'greetDone' }] }),
    ]);

    await expect(
      runActionHandlerAsync(session as any, {
        name: 'Greet',
        plugin: PLUGIN_ID,
      })
    ).rejects.toThrow('my-plugin has no action named Greet.');
  });
});

describe('listActionsHandlerAsync', () => {
  it('lists actions and added files, leaving out raw handlers', async () => {
    const session = fakeSession([
      plugin({
        definitions: [
          GREET,
          { Name: 'execute', Description: 'Runs code', Args: [] },
        ],
        scripts: [{ name: 'Tools', hash: 'abc' }],
      }),
    ]);

    const result = await listActionsHandlerAsync(session as any);

    expect(result.actions).toEqual([
      {
        pluginId: PLUGIN_ID,
        name: 'Greet',
        description: 'Says hello',
        args: [],
      },
    ]);
    expect(result.files).toEqual([
      { pluginId: PLUGIN_ID, name: 'Tools', hash: 'abc' },
    ]);
  });

  it('lists the arguments of each action', async () => {
    const session = fakeSession([
      plugin({
        definitions: [
          {
            ...GREET,
            Args: [
              { Type: 'string', Name: 'name', Description: 'Who to greet' },
              {
                Type: 'number',
                Name: 'times',
                Description: 'How often',
                Optional: true,
              },
            ],
          },
        ],
      }),
    ]);

    const result = await listActionsHandlerAsync(session as any);

    expect(result.actions[0].args).toEqual([
      {
        name: 'name',
        type: 'string',
        description: 'Who to greet',
        optional: false,
      },
      {
        name: 'times',
        type: 'number',
        description: 'How often',
        optional: true,
      },
    ]);
  });
});

describe('removeActionFileHandlerAsync', () => {
  it('removes a file by its path or its name', async () => {
    const session = fakeSession([plugin()]);

    const result = await removeActionFileHandlerAsync(session as any, {
      plugin: PLUGIN_ID,
      file: path.join('somewhere', 'Tools.lua'),
    });

    expect(session.removeScriptAsync).toHaveBeenCalledWith(PLUGIN_ID, 'Tools');
    expect(result.summary).toBe('Removed Tools from my-plugin.');
  });

  it('needs --plugin', async () => {
    const session = fakeSession([plugin()]);

    await expect(
      removeActionFileHandlerAsync(session as any, { file: 'Tools' })
    ).rejects.toThrow('action remove needs --plugin');
  });
});
