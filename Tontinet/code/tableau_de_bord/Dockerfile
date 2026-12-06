# Image Nginx du point d'entrée, avec le tableau de bord de l'organisatrice.
# 1) construction de la page (React + TypeScript + Tailwind)
FROM node:22-alpine AS construction
WORKDIR /src
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

# 2) Nginx sert la page sous /tableau/ (nginx.conf est monté par docker-compose)
FROM nginx:1.29-alpine
COPY --from=construction /src/dist /usr/share/nginx/html/tableau
