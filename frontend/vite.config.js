import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// The FastAPI service serves the built files from /static, so the build goes straight into its static folder and is
// committed: the Docker image and the AWS server need no Node. File names are fixed so a rebuild gives a small diff.
export default defineConfig({
  base: "/static/",
  plugins: [react()],
  build: {
    outDir: "../rag-service/app/static",
    emptyOutDir: true,
    assetsInlineLimit: 0, // the Content-Security-Policy allows only files from this site
    modulePreload: { polyfill: false },
    rollupOptions: {
      output: {
        entryFileNames: "app.js",
        chunkFileNames: "[name].js",
        assetFileNames: (asset) => (asset.names?.some((name) => name.endsWith(".css")) ? "style.css" : "[name][extname]"),
      },
    },
  },
  server: { proxy: { "/demo": "http://localhost:8000" } },
});
