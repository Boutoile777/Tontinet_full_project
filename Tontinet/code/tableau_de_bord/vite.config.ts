import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// En développement (npm run dev), l'API, l'état des répliques et le flux MQTT
// passent par Nginx (https://localhost:8443) : mêmes chemins qu'en production.
const service = 'https://localhost:8443'
const relais = { target: service, secure: false, changeOrigin: true }

export default defineConfig({
  base: '/tableau/',
  build: { chunkSizeWarningLimit: 1200 }, // Recharts + mqtt.js : un seul fichier, servi compressé
  plugins: [react(), tailwindcss()],
  server: {
    proxy: {
      '^/(tontines|collecteurs|organisatrice|repliques|cotisations|signalements)': relais,
      '/mqtt': { ...relais, ws: true },
    },
  },
})
