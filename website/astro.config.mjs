import { defineConfig } from 'astro/config';

export default defineConfig({
  site: 'https://maneki.shubham.club',
  build: { inlineStylesheets: 'auto' },
  vite: { build: { assetsInlineLimit: 0 } },
});
