FROM cloudron/base:5.0.0@sha256:04fd70dbd8ad6149c19de39e35718e024417c3e01dc9c6637eaf4a41ec4e596c AS base

WORKDIR /app/code

FROM base AS librechat_builder

RUN mkdir -p /app/code/librechat

WORKDIR /app/code/librechat

# renovate: datasource=github-releases depName=danny-avila/LibreChat versioning=semver extractVersion=^v(?<version>(?!.*-rc).+)$
ARG LIBRECHAT_VERSION=v0.7.7

RUN curl -L "https://github.com/danny-avila/LibreChat/archive/refs/tags/${LIBRECHAT_VERSION}.tar.gz" | tar -xz -C /app/code/librechat --strip-components 1 -f -

ENV NODE_OPTIONS="--max-old-space-size=2048"
RUN npm install --no-audit && \
    npm run frontend && \
    npm prune --production && \
    npm cache clean --force

RUN rm -rf /app/code/librechat/client/public && \
    rm -rf /app/code/librechat/api/logs && \
    rm -rf /app/code/librechat/uploads && \
    rm -rf /app/code/librechat/data

FROM base AS runner

# Install MeiliSearch
RUN curl -L https://install.meilisearch.com | sh && \
    mv meilisearch /usr/local/bin/ && \
    chmod +x /usr/local/bin/meilisearch

COPY --from=librechat_builder --chown=cloudron:cloudron /app/code/librechat /app/code/librechat

# Setup symlinks for persistent and temporary data
RUN ln -sf /app/data/public /app/code/librechat/client/public && \
    ln -sf /app/data/logs /app/code/librechat/api/logs && \
    ln -sf /app/data/data /app/code/librechat/data && \
    ln -sf /app/data/uploads /app/code/librechat/uploads && \
    ln -sf /app/data/librechat.yaml /app/code/librechat/librechat.yaml

# Add supervisor configs
COPY supervisor/* /etc/supervisor/conf.d/
RUN sed -e 's,^logfile=.*$,logfile=/run/supervisord.log,' -i /etc/supervisor/supervisord.conf

COPY start.sh default.env /app/pkg/

CMD ["/app/pkg/start.sh"]
