/**
 * Where a Rojo project's files land in the tree it builds, read from
 * `rojo sourcemap`.
 */

import * as path from 'path';
import { execa } from 'execa';

export interface SourcemapNode {
  name: string;
  filePaths?: string[];
  children?: SourcemapNode[];
}

export interface SourcemapFile {
  /** The instance names from the built tree's root down to the file's instance, the root included. */
  instancePath: string[];
  /** As the sourcemap gives it: relative to the project folder. */
  filePath: string;
}

export async function readSourcemapAsync(
  projectDir: string
): Promise<SourcemapNode> {
  const { stdout } = await execa(
    'rojo',
    ['sourcemap', 'default.project.json'],
    { cwd: projectDir }
  );
  return JSON.parse(stdout);
}

export function listSourcemapFiles(root: SourcemapNode): SourcemapFile[] {
  const files: SourcemapFile[] = [];
  const visit = (node: SourcemapNode, parentPath: string[]) => {
    const instancePath = [...parentPath, node.name];
    for (const filePath of node.filePaths ?? []) {
      files.push({ instancePath, filePath });
    }
    for (const child of node.children ?? []) {
      visit(child, instancePath);
    }
  };
  visit(root, []);
  return files;
}

/**
 * The names from the built tree's root (not included) down to the instance
 * `file` becomes, or `undefined` when the project doesn't build it.
 */
export function findInstancePath(
  root: SourcemapNode,
  projectDir: string,
  file: string
): string[] | undefined {
  const target = normalize(path.resolve(file));
  const match = listSourcemapFiles(root).find(
    ({ filePath }) => normalize(path.resolve(projectDir, filePath)) === target
  );
  return match?.instancePath.slice(1);
}

function normalize(filePath: string): string {
  return process.platform === 'win32' ? filePath.toLowerCase() : filePath;
}
