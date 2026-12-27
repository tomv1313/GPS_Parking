import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

function getPmtilesBuildHash(): string {
  try {
    const p = path.resolve(process.cwd(), 'public/data/caba_estacionamiento.pmtiles');
    if (fs.existsSync(p)) {
      return crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex').slice(0, 12);
    }
  } catch {
    // ignore
  }
  return 'dev';
}

export default defineConfig({
  plugins: [react()],
  define: {
    __PMTILES_BUILD_HASH__: JSON.stringify(getPmtilesBuildHash()),
  },
  server: {
    host: '127.0.0.1',
    port: 5173,
    proxy: {
      '/api': 'http://127.0.0.1:8080',
    },
  },
  build: {
    outDir: 'dist',
    sourcemap: false,
    rollupOptions: {
      output: {
        manualChunks(id) {
          if (id.includes('node_modules/maplibre-gl') || id.includes('node_modules/pmtiles')) {
            return 'vendor-map';
          }
          if (id.includes('node_modules/firebase') || id.includes('node_modules/@firebase')) {
            return 'vendor-firebase';
          }
          if (
            id.includes('node_modules/react') ||
            id.includes('node_modules/react-dom') ||
            id.includes('node_modules/lucide-react')
          ) {
            return 'vendor-ui';
          }
          return undefined;
        },
      },
    },
  },
});
