import { createHash } from 'crypto';
import * as fs from 'fs/promises';
import * as os from 'os';
import * as path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  buildManagedPluginAsync,
  resolveManagedPluginIdAsync,
} from './managed-plugin-builder.js';
import { StudioBridgeError } from '../messages/studio-bridge-error.js';

let tempDir: string;

beforeEach(async () => {
  tempDir = await fs.mkdtemp(path.join(os.tmpdir(), 'managed-plugin-test-'));
});

afterEach(async () => {
  await fs.rm(tempDir, { recursive: true, force: true });
});

async function makeProjectAsync(
  name: string,
  packageJson?: unknown
): Promise<string> {
  const dir = path.join(tempDir, name);
  await fs.mkdir(dir);
  await fs.writeFile(path.join(dir, 'default.project.json'), '{}');
  if (packageJson !== undefined) {
    await fs.writeFile(
      path.join(dir, 'package.json'),
      JSON.stringify(packageJson)
    );
  }
  return dir;
}

function fakeBuildContext(transformed: Buffer) {
  const buildDir = path.join(tempDir, 'build');
  return {
    resolvePath: (relative: string) => path.join(buildDir, relative),
    rojoBuildAsync: vi.fn(async () => {
      await fs.mkdir(buildDir, { recursive: true });
      return undefined;
    }),
    executeLuneTransformScriptAsync: vi.fn(
      async (_script: string, _input: string, output: string) => {
        await fs.writeFile(output, transformed);
      }
    ),
    cleanupAsync: vi.fn(async () => {}),
  };
}

describe('resolveManagedPluginIdAsync', () => {
  it("uses the package.json's name", async () => {
    const dir = await makeProjectAsync('folder', {
      name: '@quenty/some-plugin',
    });

    expect(await resolveManagedPluginIdAsync(dir)).toBe('@quenty/some-plugin');
  });

  it('falls back to the folder name', async () => {
    const dir = await makeProjectAsync('my-plugin');

    expect(await resolveManagedPluginIdAsync(dir)).toBe('my-plugin');
  });
});

describe('buildManagedPluginAsync', () => {
  it('builds the project, transforms it, and hashes the result', async () => {
    const dir = await makeProjectAsync('my-plugin', { name: 'my-plugin' });
    const transformed = Buffer.from('transformed model');
    const buildContext = fakeBuildContext(transformed);

    const build = await buildManagedPluginAsync(dir, {
      createBuildContextAsync: async () => buildContext,
    });

    expect(build).toEqual({
      pluginId: 'my-plugin',
      hash: createHash('sha256').update(transformed).digest('hex'),
      data: transformed,
    });
    expect(buildContext.rojoBuildAsync).toHaveBeenCalledWith({
      projectPath: path.join(dir, 'default.project.json'),
      output: buildContext.resolvePath('built.rbxm'),
      cwd: dir,
    });
    expect(buildContext.executeLuneTransformScriptAsync).toHaveBeenCalledWith(
      expect.stringMatching(/transform-managed-plugin\.lua$/),
      buildContext.resolvePath('built.rbxm'),
      buildContext.resolvePath('managed.rbxm')
    );
    expect(buildContext.cleanupAsync).toHaveBeenCalled();
  });

  it('explains a folder without a Rojo project', async () => {
    await expect(buildManagedPluginAsync(tempDir)).rejects.toMatchObject({
      code: 'MANAGED_PLUGIN_NOT_FOUND',
    });
  });

  it('explains a failed Rojo build and cleans up', async () => {
    const dir = await makeProjectAsync('broken');
    const buildContext = fakeBuildContext(Buffer.from(''));
    buildContext.rojoBuildAsync.mockRejectedValue(new Error('rojo exploded'));

    const promise = buildManagedPluginAsync(dir, {
      createBuildContextAsync: async () => buildContext,
    });

    await expect(promise).rejects.toBeInstanceOf(StudioBridgeError);
    await expect(promise).rejects.toMatchObject({
      code: 'MANAGED_PLUGIN_BUILD_FAILED',
    });
    expect(buildContext.cleanupAsync).toHaveBeenCalled();
  });
});
