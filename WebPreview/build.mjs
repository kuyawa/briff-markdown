import { build } from 'esbuild';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const outfile = path.join(root, 'BriffMarkdown/Resources/Web/vendor/preview-renderer.js');

await build({
  entryPoints: [path.join(here, 'renderer-entry.js')],
  outfile,
  bundle: true,
  minify: true,
  format: 'iife',
  platform: 'browser',
  target: ['safari16'],
  legalComments: 'inline',
  define: { 'process.env.NODE_ENV': '"production"' },
});

console.log(`Built ${path.relative(root, outfile)}`);
