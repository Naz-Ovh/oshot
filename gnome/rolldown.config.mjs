import {readFileSync} from 'node:fs';
import {defineConfig} from 'rolldown';

export default defineConfig({
    input: 'extension.ts',
    platform: 'neutral',
    external: [/^(gi|resource):\/\//],
    plugins: [{
        name: 'gnome-metadata',
        generateBundle() {
            this.emitFile({
                type: 'asset',
                fileName: 'metadata.json',
                source: readFileSync('metadata.json', 'utf8'),
            });
        },
    }],
    output: {
        dir: '../build/gnome-extension',
        entryFileNames: 'extension.js',
        format: 'es',
        minify: true,
    },
});
