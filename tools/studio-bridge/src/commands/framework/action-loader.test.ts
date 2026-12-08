/**
 * Tests for action-loader: scanning .lua files and computing content hashes.
 */

import { createHash } from 'crypto';
import * as fs from 'fs/promises';
import * as os from 'os';
import * as path from 'path';
import { describe, it, expect, beforeEach, afterEach } from 'vitest';
import { loadActionSourcesAsync } from './action-loader.js';

let tmpDir: string;

beforeEach(async () => {
  tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), 'action-loader-'));
});

afterEach(async () => {
  await fs.rm(tmpDir, { recursive: true, force: true });
});

function sha256(content: string): string {
  return createHash('sha256').update(content).digest('hex');
}

describe('loadActionSourcesAsync', () => {
  it('loads .lua files from a flat directory', async () => {
    const source = 'local M = {} return M';
    await fs.writeFile(path.join(tmpDir, 'hello.lua'), source);

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results).toHaveLength(1);
    expect(results[0].name).toBe('hello');
    expect(results[0].source).toBe(source);
    expect(results[0].relativePath).toBe('hello.lua');
  });

  it('computes SHA-256 hash of source content', async () => {
    const source = 'return function() end';
    await fs.writeFile(path.join(tmpDir, 'test.lua'), source);

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results).toHaveLength(1);
    expect(results[0].hash).toBe(sha256(source));
  });

  it('different content produces different hashes', async () => {
    await fs.writeFile(path.join(tmpDir, 'a.lua'), 'version 1');
    await fs.writeFile(path.join(tmpDir, 'b.lua'), 'version 2');

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results).toHaveLength(2);
    const hashA = results.find((r) => r.name === 'a')!.hash;
    const hashB = results.find((r) => r.name === 'b')!.hash;
    expect(hashA).not.toBe(hashB);
  });

  it('identical content produces identical hashes', async () => {
    const source = 'local x = 42';
    const subDir = path.join(tmpDir, 'sub');
    await fs.mkdir(subDir);
    await fs.writeFile(path.join(tmpDir, 'a.lua'), source);
    await fs.writeFile(path.join(subDir, 'b.lua'), source);

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results).toHaveLength(2);
    const hashA = results.find((r) => r.name === 'a')!.hash;
    const hashB = results.find((r) => r.name === 'b')!.hash;
    expect(hashA).toBe(hashB);
  });

  it('recursively scans subdirectories', async () => {
    const subDir = path.join(tmpDir, 'nested', 'deep');
    await fs.mkdir(subDir, { recursive: true });
    await fs.writeFile(path.join(subDir, 'deep.lua'), 'return nil');

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results).toHaveLength(1);
    expect(results[0].name).toBe('deep');
    expect(results[0].relativePath).toBe(
      path.join('nested', 'deep', 'deep.lua')
    );
  });

  it('ignores non-.lua files', async () => {
    await fs.writeFile(path.join(tmpDir, 'script.luau'), 'not included');
    await fs.writeFile(path.join(tmpDir, 'module.ts'), 'not included');
    await fs.writeFile(path.join(tmpDir, 'action.lua'), 'included');

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results).toHaveLength(1);
    expect(results[0].name).toBe('action');
  });

  it('skips .spec.lua files', async () => {
    await fs.writeFile(path.join(tmpDir, 'action.lua'), 'included');
    await fs.writeFile(path.join(tmpDir, 'action.spec.lua'), 'not included');

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results.map((r) => r.name)).toEqual(['action']);
  });

  it('finds every shipped action and none of their specs', async () => {
    const results = await loadActionSourcesAsync();

    expect(results.map((r) => r.name).sort()).toEqual([
      'ActionReply',
      'CaptureScreenshotAction',
      'ChangeWatcher',
      'EndPlaytestAction',
      'ExecuteAction',
      'ExportInstancesAction',
      'FindInstancesAction',
      'FrameRecorder',
      'GrepScriptsAction',
      'ImportInstancesAction',
      'InspectInstanceAction',
      'InstanceQuery',
      'InstanceRef',
      'PlaytestPlayersAction',
      'QueryLogsAction',
      'QueryStateAction',
      'RecordViewportAction',
      'SampleInstancesAction',
      'SampleValues',
      'ViewportCapture',
    ]);
  });

  it('orders every shipped module after the pushed modules it requires', async () => {
    const results = await loadActionSourcesAsync();
    const names = results.map((r) => r.name);

    expect(names.indexOf('FrameRecorder')).toBeLessThan(
      names.indexOf('RecordViewportAction')
    );
    for (const action of [
      'FindInstancesAction',
      'GrepScriptsAction',
      'SampleInstancesAction',
    ]) {
      expect(names.indexOf('InstanceQuery')).toBeLessThan(
        names.indexOf(action)
      );
    }
  });

  it('orders a module after the modules it requires', async () => {
    await fs.writeFile(
      path.join(tmpDir, 'a-action.lua'),
      'local Lib = require("Lib")\nreturn {}'
    );
    await fs.writeFile(path.join(tmpDir, 'Lib.lua'), 'return {}');

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results.map((r) => r.name)).toEqual(['Lib', 'a-action']);
  });

  it('changes a module hash when a module it requires changes', async () => {
    const actionPath = path.join(tmpDir, 'action.lua');
    const libPath = path.join(tmpDir, 'Lib.lua');
    await fs.writeFile(actionPath, 'local Lib = require("Lib")\nreturn {}');
    await fs.writeFile(libPath, 'return { version = 1 }');
    const before = await loadActionSourcesAsync(tmpDir);

    await fs.writeFile(libPath, 'return { version = 2 }');
    const after = await loadActionSourcesAsync(tmpDir);

    const hashOf = (results: typeof before, name: string) =>
      results.find((r) => r.name === name)!.hash;
    expect(hashOf(after, 'action')).not.toBe(hashOf(before, 'action'));
  });

  it('ignores requires of modules it does not push', async () => {
    const source = 'local Maid = require("Maid")\nreturn {}';
    await fs.writeFile(path.join(tmpDir, 'action.lua'), source);

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results[0].hash).toBe(sha256(source));
  });

  it('rejects modules that require each other in a cycle', async () => {
    await fs.writeFile(path.join(tmpDir, 'A.lua'), 'require("B")');
    await fs.writeFile(path.join(tmpDir, 'B.lua'), 'require("A")');

    await expect(loadActionSourcesAsync(tmpDir)).rejects.toThrow(/cycle/);
  });

  it('returns empty array for empty directory', async () => {
    const results = await loadActionSourcesAsync(tmpDir);
    expect(results).toHaveLength(0);
  });

  it('returns empty array for non-existent directory', async () => {
    const results = await loadActionSourcesAsync(path.join(tmpDir, 'nope'));
    expect(results).toHaveLength(0);
  });

  it('hash is a 64-character hex string (SHA-256)', async () => {
    await fs.writeFile(path.join(tmpDir, 'check.lua'), 'content');

    const results = await loadActionSourcesAsync(tmpDir);

    expect(results[0].hash).toMatch(/^[0-9a-f]{64}$/);
  });
});
