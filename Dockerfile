# Multi-stage Dockerfile for Rayban Studio

ARG RAYBAN_NODE_IMAGE=node:22-alpine
FROM ${RAYBAN_NODE_IMAGE} AS builder
WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY . .
RUN npm run build

FROM ${RAYBAN_NODE_IMAGE} AS runner
WORKDIR /app

ENV NODE_ENV=production
ENV RAYBAN_HOST=0.0.0.0
ENV RAYBAN_PORT=4188

COPY package*.json ./
RUN npm ci --omit=dev

COPY --from=builder /app/dist ./dist
COPY --from=builder /app/.ssr-build ./.ssr-build
COPY --from=builder /app/server ./server
COPY --from=builder /app/scripts ./scripts
RUN mkdir -m 0700 /app/.data && chown node:node /app/.data

USER node

EXPOSE 4188

VOLUME ["/app/.data"]

CMD ["node", "server/index.mjs"]
