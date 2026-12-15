# Production image for the marketing site (oewang.com).
#
# `adapter-node` builds a standalone server under `build/` that runs on bun
# without dev dependencies or source files.

FROM oven/bun:1 AS build

WORKDIR /app

COPY package.json bun.lock ./
RUN bun install --frozen-lockfile --ignore-scripts

COPY . .
RUN bun run build

RUN rm -rf node_modules && bun install --frozen-lockfile --ignore-scripts --production

FROM oven/bun:1-slim AS runtime

RUN apt-get update \
 && apt-get install -y --no-install-recommends curl \
 && rm -rf /var/lib/apt/lists/*

RUN useradd --system --create-home --uid 10004 oewang

WORKDIR /app
COPY --from=build --chown=oewang:oewang /app/build build
COPY --from=build --chown=oewang:oewang /app/node_modules node_modules
COPY --from=build --chown=oewang:oewang /app/package.json package.json

USER oewang

ENV NODE_ENV=production
ENV PORT=3003
EXPOSE 3003

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:3003/health || exit 1

CMD ["bun", "run", "build/index.js"]
