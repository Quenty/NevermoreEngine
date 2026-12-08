import * as fs from 'fs/promises';
import * as os from 'os';
import * as path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  assertNotManagedOnly,
  ensureManagedPluginAsync,
  installManagedPluginAsync,
  resolvePluginReferenceAsync,
  uninstallManagedPluginAsync,
  findCodeParentAsync,
} from './managed-plugins.js';
import { ACTIONS_PLUGIN_ID } from '../../plugin/actions-plugin.js';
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
  return { pluginId: BUILD.pluginId, hash, definitions: [], scripts: [] };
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

describe('resolvePluginReferenceAsync', () => {
  let tempDir: string;

  beforeEach(async () => {
    tempDir = await fs.mkdtemp(path.join(os.tmpdir(), 'managed-resolve-'));
    await fs.writeFile(path.join(tempDir, 'default.project.json'), '{}');
    await fs.writeFile(
      path.join(tempDir, 'package.json'),
      JSON.stringify({ name: BUILD.pluginId })
    );
    await fs.mkdir(path.join(tempDir, 'scripts', 'nested'), {
      recursive: true,
    });
  });

  afterEach(async () => {
    await fs.rm(tempDir, { recursive: true, force: true });
  });

  it('takes a folder as a project', async () => {
    expect(await resolvePluginReferenceAsync(tempDir)).toEqual({
      kind: 'project',
      projectDir: path.resolve(tempDir),
      pluginId: BUILD.pluginId,
    });
  });

  it('takes anything else as an id', async () => {
    expect(await resolvePluginReferenceAsync('other-plugin')).toEqual({
      kind: 'id',
      pluginId: 'other-plugin',
    });
  });

  it('finds the project from the file with no value', async () => {
    const file = path.join(tempDir, 'scripts', 'nested', 'Hello.lua');

    const reference = await resolvePluginReferenceAsync('', file);

    expect(reference).toMatchObject({
      kind: 'project',
      projectDir: path.resolve(tempDir),
    });
  });

  it('needs a file when there is no value', async () => {
    await expect(resolvePluginReferenceAsync('')).rejects.toThrow(
      '--plugin needs a project folder'
    );
  });
});

describe('ensureManagedPluginAsync', () => {
  it('installs a project', async () => {
    const session = fakeSession();

    const result = await ensureManagedPluginAsync(
      session as any,
      { kind: 'project', projectDir: 'dir', pluginId: BUILD.pluginId },
      { buildAsync: async () => BUILD }
    );

    expect(result.pluginId).toBe(BUILD.pluginId);
    expect(result.install?.status).toBe('installed');
  });

  it('takes an id that is installed', async () => {
    const session = fakeSession({ installed: [installed('hash')] });

    const result = await ensureManagedPluginAsync(session as any, {
      kind: 'id',
      pluginId: BUILD.pluginId,
    });

    expect(result).toEqual({ pluginId: BUILD.pluginId });
  });

  it("refuses an id that isn't installed", async () => {
    const session = fakeSession();

    await expect(
      ensureManagedPluginAsync(session as any, {
        kind: 'id',
        pluginId: 'other-plugin',
      })
    ).rejects.toThrow("other-plugin isn't installed in Place1.");
  });

  it("refuses studio-bridge's own actions", async () => {
    const session = fakeSession();

    await expect(
      ensureManagedPluginAsync(session as any, {
        kind: 'id',
        pluginId: ACTIONS_PLUGIN_ID,
      })
    ).rejects.toThrow("studio-bridge's own actions don't take code");
  });
});

describe('listPluginsHandlerAsync', () => {
  it("lists the session's managed plugins", async () => {
    const plugins: ManagedPluginInfo[] = [
      {
        pluginId: BUILD.pluginId,
        hash: BUILD.hash,
        definitions: [{ Name: 'Count', Description: 'Counts', Args: [] }],
        scripts: [],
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

describe('findCodeParentAsync', () => {
  const projectDir = path.resolve('project');
  const reference = {
    kind: 'project' as const,
    projectDir,
    pluginId: 'my-plugin',
  };
  const readSourcemap = async () => ({
    name: 'my-plugin',
    children: [
      {
        name: 'modules',
        children: [{ name: 'Tools', filePaths: ['src/modules/Tools.lua'] }],
      },
    ],
  });

  it('puts a file beside the module the project builds it into', async () => {
    expect(
      await findCodeParentAsync(
        reference,
        path.join(projectDir, 'src', 'modules', 'Tools.lua'),
        readSourcemap
      )
    ).toEqual(['modules']);
  });

  it('puts code at the root without a file the project builds', async () => {
    expect(
      await findCodeParentAsync(
        reference,
        path.join(projectDir, 'Elsewhere.lua'),
        readSourcemap
      )
    ).toBeUndefined();
    expect(
      await findCodeParentAsync(reference, undefined, readSourcemap)
    ).toBeUndefined();
  });

  it('puts code at the root of a plugin named by id', async () => {
    expect(
      await findCodeParentAsync(
        { kind: 'id', pluginId: 'my-plugin' },
        'Tools.lua',
        readSourcemap
      )
    ).toBeUndefined();
  });
});
