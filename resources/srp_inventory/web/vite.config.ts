// srp_inventory - vite.config.ts
// base './' so built asset URLs are relative and resolve under the nui:// scheme.
// outDir 'dist' / assetsDir 'assets' match the paths declared in fxmanifest.lua.
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

export default defineConfig({
  plugins: [react()],
  base: './',
  build: {
    outDir: 'dist',
    assetsDir: 'assets',
    emptyOutDir: true,
    // A single chunk keeps NUI loading simple and the `files {}` glob trivial.
    chunkSizeWarningLimit: 2000
  }
});
