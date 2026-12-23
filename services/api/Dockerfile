# syntax=docker/dockerfile:1

FROM node:24-alpine AS builder
WORKDIR /app

COPY package.json package-lock.json tsconfig.base.json ./
COPY services/api/package.json services/api/
COPY tools/import-exercises/package.json tools/import-exercises/

RUN npm ci

COPY services/api/tsconfig.json services/api/
COPY services/api/src services/api/src
COPY services/api/migrations services/api/migrations
COPY tools/import-exercises/tsconfig.json tools/import-exercises/
COPY tools/import-exercises/src tools/import-exercises/src
COPY openapi.yaml ./
COPY content ./content

RUN npm run build && npm prune --omit=dev

FROM node:24-alpine AS runtime
WORKDIR /app

ENV NODE_ENV=production
ENV PORT=3000
ENV MEDIA_DIR=/data/media

COPY --from=builder /app/package.json /app/package-lock.json ./
COPY --from=builder /app/node_modules ./node_modules
COPY --from=builder /app/openapi.yaml ./openapi.yaml
COPY --from=builder /app/content ./content
COPY --from=builder /app/services/api/package.json ./services/api/package.json
COPY --from=builder /app/services/api/dist ./services/api/dist
COPY --from=builder /app/services/api/migrations ./services/api/migrations
COPY --from=builder /app/tools/import-exercises/package.json ./tools/import-exercises/package.json
COPY --from=builder /app/tools/import-exercises/dist ./tools/import-exercises/dist

RUN chmod +x /app/tools/import-exercises/dist/index.js /app/services/api/dist/cli/create-admin.js /app/services/api/dist/cli/seed-dev.js \
  && ln -s /app/tools/import-exercises/dist/index.js /usr/local/bin/import-exercises \
  && ln -s /app/services/api/dist/cli/create-admin.js /usr/local/bin/create-admin \
  && ln -s /app/services/api/dist/cli/seed-dev.js /usr/local/bin/seed-dev \
  && mkdir -p /data/media \
  && chown -R node:node /app /data/media

USER node
WORKDIR /app/services/api

EXPOSE 3000

CMD ["node", "dist/index.js"]
