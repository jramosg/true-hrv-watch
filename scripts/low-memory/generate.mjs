import { generateOptimizedProject, getConfig } from '@markw65/monkeyc-optimizer';
import { readFile, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const workspace = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const products = process.argv[3] === 'export'
  ? ['fr245', 'fenix6', 'fenix6s', 'enduro']
  : [process.argv[4]];
const config = await getConfig({
  workspace,
  sdkPath: resolve(process.argv[2]) + '/',
  jungleFiles: join(workspace, 'monkey.jungle'),
  products,
  outputPath: 'bin/low-memory',
  releaseBuild: true,
  ignore_settings_files: true,
});
const { jungleFiles } = await generateOptimizedProject(config);
// Override only the source paths. Keep Garmin's original resource and device
// selection for the full Store export, including all non-legacy products.
const lines = (await readFile(jungleFiles, 'utf8')).split('\n');
const overrides = products.map(product => {
  const line = lines.find(s => s.startsWith(product + '.sourcePath = '));
  if (!line) throw new Error('Missing optimized source for ' + product);
  return line;
});
await writeFile(join(dirname(jungleFiles), 'sources.jungle'), overrides.join('\n') + '\n');
