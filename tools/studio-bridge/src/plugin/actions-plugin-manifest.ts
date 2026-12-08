/**
 * A hash per action of studio-bridge's actions plugin, so a playtest running
 * an older build can be warned about only when the action a command runs
 * changed. Derived from the built project, so an action needs no bookkeeping:
 * its hash covers its own folder in the tree (`Actions/<group>/<command>/`)
 * and every other file in the build, and its name is the `Name` it registers.
 */

import { createHash } from 'crypto';
import * as fs from 'fs/promises';
import * as path from 'path';
import { execa } from 'execa';

export interface ActionManifestEntry {
  /** The command the action belongs to, as its folder names it: `explorer find`. */
  command: string;
  hash: string;
}

/** Action name, as registered, to its entry. */
export type ActionManifest = Record<string, ActionManifestEntry>;

export interface SourceFile {
  /** Where it sits in the built tree: instance names joined with `/`. */
  path: string;
  text: string;
}

const ACTION_FOLDER = /(?:^|\/)Actions\/([^/]+)\/([^/]+)\//;
const REGISTERED_NAME =
  /Register(?:Handler|Action)\(\s*\{\s*Name\s*=\s*"([^"]+)"/g;

export function computeActionManifest(files: SourceFile[]): ActionManifest {
  const shared: SourceFile[] = [];
  const folders = new Map<string, { command: string; files: SourceFile[] }>();

  for (const file of files) {
    const match = ACTION_FOLDER.exec(file.path);
    if (!match) {
      shared.push(file);
      continue;
    }
    const folder = file.path.slice(0, match.index + match[0].length);
    const entry = folders.get(folder) ?? {
      command: `${match[1]} ${match[2]}`,
      files: [],
    };
    entry.files.push(file);
    folders.set(folder, entry);
  }

  const sharedHash = hashFiles(shared);
  const manifest: ActionManifest = {};
  for (const [folder, { command, files: folderFiles }] of folders) {
    const names = folderFiles.flatMap((file) =>
      [...file.text.matchAll(REGISTERED_NAME)].map((m) => m[1])
    );
    if (names.length === 0) {
      throw new Error(
        `No action in ${folder} registers with an inline definition, as in registry:RegisterHandler({ Name = "..." }).`
      );
    }
    const hash = createHash('sha256')
      .update(sharedHash)
      .update(hashFiles(folderFiles))
      .digest('hex');
    for (const name of names) {
      manifest[name] = { command, hash };
    }
  }
  return manifest;
}

/** The manifest of the Rojo project in `projectDir`, read through its sourcemap. */
export async function createActionManifestAsync(
  projectDir: string
): Promise<ActionManifest> {
  const { stdout } = await execa('rojo', ['sourcemap', 'default.project.json'], {
    cwd: projectDir,
  });
  const sources: { path: string; filePath: string }[] = [];
  collectSources(JSON.parse(stdout), '', sources);

  const files = await Promise.all(
    sources
      .filter(
        ({ filePath }) =>
          filePath.endsWith('.lua') && !filePath.endsWith('.spec.lua')
      )
      .map(async ({ path: instancePath, filePath }) => ({
        path: instancePath,
        text: await fs.readFile(path.join(projectDir, filePath), 'utf-8'),
      }))
  );
  return computeActionManifest(files);
}

interface SourcemapNode {
  name: string;
  filePaths?: string[];
  children?: SourcemapNode[];
}

function collectSources(
  node: SourcemapNode,
  parentPath: string,
  into: { path: string; filePath: string }[]
): void {
  const instancePath = parentPath ? `${parentPath}/${node.name}` : node.name;
  for (const filePath of node.filePaths ?? []) {
    into.push({ path: instancePath, filePath });
  }
  for (const child of node.children ?? []) {
    collectSources(child, instancePath, into);
  }
}

function hashFiles(files: SourceFile[]): string {
  const hash = createHash('sha256');
  for (const file of [...files].sort((a, b) => a.path.localeCompare(b.path))) {
    hash.update(file.path).update('\0');
    hash.update(file.text.replace(/\r\n/g, '\n')).update('\0');
  }
  return hash.digest('hex');
}
