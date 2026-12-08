import * as path from 'path';
import { describe, it, expect } from 'vitest';
import {
  findInstancePath,
  listSourcemapFiles,
  type SourcemapNode,
} from './rojo-sourcemap.js';

const projectDir = path.resolve('project');

const sourcemap: SourcemapNode = {
  name: 'my-plugin',
  filePaths: ['src/init.server.lua', 'default.project.json'],
  children: [
    {
      name: 'modules',
      children: [
        {
          name: 'Server',
          children: [
            { name: 'Tools', filePaths: ['src/modules/Server/Tools.lua'] },
          ],
        },
      ],
    },
  ],
};

describe('listSourcemapFiles', () => {
  it('lists each file with the instance names down to it', () => {
    expect(listSourcemapFiles(sourcemap)).toContainEqual({
      instancePath: ['my-plugin', 'modules', 'Server', 'Tools'],
      filePath: 'src/modules/Server/Tools.lua',
    });
  });
});

describe('findInstancePath', () => {
  it('finds the instance a file builds into, below the root', () => {
    expect(
      findInstancePath(
        sourcemap,
        projectDir,
        path.join(projectDir, 'src', 'modules', 'Server', 'Tools.lua')
      )
    ).toEqual(['modules', 'Server', 'Tools']);
  });

  it('finds nothing for a file the project does not build', () => {
    expect(
      findInstancePath(sourcemap, projectDir, path.join(projectDir, 'x.lua'))
    ).toBeUndefined();
  });
});
