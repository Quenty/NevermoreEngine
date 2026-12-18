import { describe, it, expect } from 'vitest';
import {
  computeActionManifest,
  type SourceFile,
} from './actions-plugin-manifest.js';

const ACTIONS = 'StudioBridgeActionsPlugin/modules/Shared/Actions';

function action(group: string, command: string, name: string): SourceFile {
  return {
    path: `${ACTIONS}/${group}/${command}/${name}Action`,
    text: `registry:RegisterHandler({\n\t\tName = "${name}",\n\t}, handler)`,
  };
}

const library: SourceFile = {
  path: 'StudioBridgeActionsPlugin/modules/Shared/Libraries/InstanceQuery',
  text: 'return {}',
};

describe('computeActionManifest', () => {
  it('names each action by what it registers, under its command', () => {
    const manifest = computeActionManifest([
      action('explorer', 'find', 'findInstances'),
      library,
    ]);

    expect(manifest.findInstances.command).toBe('explorer find');
  });

  it('changes only the hash of the action that changed', () => {
    const find = action('explorer', 'find', 'findInstances');
    const info = action('process', 'info', 'queryState');
    const before = computeActionManifest([find, info, library]);

    const after = computeActionManifest([
      { ...find, text: `${find.text}\n-- changed` },
      info,
      library,
    ]);

    expect(after.findInstances.hash).not.toBe(before.findInstances.hash);
    expect(after.queryState.hash).toBe(before.queryState.hash);
  });

  it('changes every hash when a file outside the actions changes', () => {
    const files = [action('explorer', 'find', 'findInstances'), library];
    const before = computeActionManifest(files);

    const after = computeActionManifest([
      files[0],
      { ...library, text: 'return { changed = true }' },
    ]);

    expect(after.findInstances.hash).not.toBe(before.findInstances.hash);
  });

  it('ignores line endings', () => {
    const find = action('explorer', 'find', 'findInstances');

    const crlf = computeActionManifest([
      { ...find, text: find.text.replace(/\n/g, '\r\n') },
    ]);

    expect(crlf).toEqual(computeActionManifest([find]));
  });

  it('refuses an action folder whose registered name it cannot find', () => {
    expect(() =>
      computeActionManifest([
        {
          path: `${ACTIONS}/explorer/find/FindInstancesAction`,
          text: 'registry:RegisterHandler(definition, handler)',
        },
      ])
    ).toThrow(/explorer\/find/);
  });
});
