import * as fs from 'fs/promises';
import * as os from 'os';
import * as path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  assertNotManagedOnly,
  installManagedPluginAsync,
  uninstallManagedPluginAsync,
} from './managed-plugins.js';
import { listPluginsHandlerAsync } from './list/list.js';
import type { ManagedPluginInfo } from '../../server/web-socket-protocol.js';

const BUILD = {
  pluginId: '@quenty/my-plugin',
  hash: 'hash-new',
  data: Buffer.from('model'),
};

function fakeSession(
  options: { context?: string; installed?: ManagedPluginInfo[] } = {}
) {
  return {
    context: options.context ?? 'edit',
    info: { placeName: 'Place1' },
    listPluginsAsync: vi.fn(async () => options.installed ?? []),
    installPluginAsync: vi.fn(
      async (pluginId: string, hash: string, _data: Buffer) => ({
        pluginId,
        hash,
        skipped: false,
      })
    ),
    uninstallPluginAsync: vi.fn(async (pluginId: string) => ({
      pluginId,
      uninstalled: pluginId === BUILD.pluginId,
    })),
  };
}

function installed(hash: string): ManagedPluginInfo {
  return { pluginId: BUILD.pluginId, hash, definitions: [] };
}

describe('installManagedPluginAsync', () => {
  it('builds and installs a plugin the session lacks', async () => {
    const session = fakeSession();

    const result = await installManagedPluginAsync(session as any, 'dir', {
      buildAsync: async () => BUILD,
    });

    expect(session.installPluginAsync).toHaveBeenCalledWith(
      BUILD.pluginId,
      BUILD.hash,
      BUILD.data
    );
    expect(result).toEqual({
      pluginId: BUILD.pluginId,
      hash: BUILD.hash,
      placeName: 'Place1',
      status: 'installed',
      summary: 'Installed @quenty/my-plugin in Place1.',
    });
  });

  it('sends nothing when the session runs the same build', async () => {
    const session = fakeSession({ installed: [installed(BUILD.hash)] });

    const result = await installManagedPluginAsync(session as any, 'dir', {
      buildAsync: async () => BUILD,
    });

    expect(session.installPluginAsync).not.toHaveBeenCalled();
    expect(result.status).toBe('unchanged');
    expect(result.summary).toBe(
      '@quenty/my-plugin is already up to date in Place1.'
    );
  });

  it('reloads a plugin installed with another build', async () => {
    const session = fakeSession({ installed: [installed('hash-old')] });

    const result = await installManagedPluginAsync(session as any, 'dir', {
      buildAsync: async () => BUILD,
    });

    expect(session.installPluginAsync).toHaveBeenCalled();
    expect(result.status).toBe('reloaded');
  });

  it('refuses a session that is not Edit', async () => {
    const session = fakeSession({ context: 'server' });

    await expect(
      installManagedPluginAsync(session as any, 'dir', {
        buildAsync: async () => BUILD,
      })
    ).rejects.toMatchObject({ code: 'MANAGED_PLUGIN_NEEDS_EDIT' });
  });
});

describe('uninstallManagedPluginAsync', () => {
  let tempDir: string;

  beforeEach(async () => {
    tempDir = await fs.mkdtemp(path.join(os.tmpdir(), 'managed-uninstall-'));
  });

  afterEach(async () => {
    await fs.rm(tempDir, { recursive: true, force: true });
  });

  it("uninstalls by the project folder's package name", async () => {
    await fs.writeFile(
      path.join(tempDir, 'package.json'),
      JSON.stringify({ name: BUILD.pluginId })
    );
    const session = fakeSession();

    const result = await uninstallManagedPluginAsync(session as any, tempDir);

    expect(session.uninstallPluginAsync).toHaveBeenCalledWith(BUILD.pluginId);
    expect(result.summary).toBe('Uninstalled @quenty/my-plugin from Place1.');
  });

  it("takes an id that isn't a folder as the plugin's id", async () => {
    const session = fakeSession();

    const result = await uninstallManagedPluginAsync(
      session as any,
      'other-plugin'
    );

    expect(session.uninstallPluginAsync).toHaveBeenCalledWith('other-plugin');
    expect(result.uninstalled).toBe(false);
    expect(result.summary).toBe(
      "other-plugin isn't installed in Place1. Nothing to remove."
    );
  });
});

describe('listPluginsHandlerAsync', () => {
  it("lists the session's managed plugins", async () => {
    const plugins: ManagedPluginInfo[] = [
      {
        pluginId: BUILD.pluginId,
        hash: BUILD.hash,
        definitions: [{ Name: 'Count', Description: 'Counts', Args: [] }],
      },
    ];
    const session = fakeSession({ installed: plugins });

    const result = await listPluginsHandlerAsync(session as any);

    expect(result).toEqual({
      placeName: 'Place1',
      plugins,
      summary: '1 managed plugin in Place1',
    });
  });
});

describe('assertNotManagedOnly', () => {
  it('allows the persistent plugin with no path or targeting', () => {
    expect(() => assertNotManagedOnly(undefined, {}, 'fix')).not.toThrow();
  });

  it.each([
    ['a path', 'plugins/my-plugin', {}],
    ['--target', undefined, { target: 'abc' }],
    ['--context', undefined, { context: 'edit' as const }],
  ])('refuses %s', (_name, projectPath, targeting) => {
    expect(() => assertNotManagedOnly(projectPath, targeting, 'fix')).toThrow(
      /only applies to a managed plugin/
    );
  });
});
