FROM cloudron/base:5.0.0@sha256:04fd70dbd8ad6149c19de39e35718e024417c3e01dc9c6637eaf4a41ec4e596c AS base

WORKDIR /app/code

FROM base AS librechat_builder

RUN mkdir -p /app/code/librechat

WORKDIR /app/code/librechat

# renovate: datasource=github-releases depName=danny-avila/LibreChat versioning=semver extractVersion=^v(?<version>[^-]+)$
ARG LIBRECHAT_VERSION=0.8.0

RUN curl -L "https://github.com/danny-avila/LibreChat/archive/refs/tags/v${LIBRECHAT_VERSION}.tar.gz" | tar -xz -C /app/code/librechat --strip-components 1 -f -

ENV NODE_OPTIONS="--max-old-space-size=2048"
RUN npm install --no-audit && \
    npm run frontend && \
    npm prune --production && \
    npm cache clean --force

RUN rm -rf /app/code/librechat/client/public && \
    rm -rf /app/code/librechat/api/logs && \
    rm -rf /app/code/librechat/logs && \
    rm -rf /app/code/librechat/uploads && \
    rm -rf /app/code/librechat/data

FROM base AS rag_api_builder


RUN mkdir -p /app/code/rag_api

WORKDIR /app/code/rag_api

# https://github.com/danny-avila/rag_api/blob/main/Dockerfile.lite

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
    pandoc \
    netcat-openbsd \
    libglx-mesa0 \
    libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

# renovate: datasource=github-releases depName=danny-avila/rag_api versioning=semver extractVersion=^v(?<version>.+)$
ARG RAG_API_VERSION=0.6.0
RUN curl -L "https://github.com/danny-avila/rag_api/archive/refs/tags/v${RAG_API_VERSION}.tar.gz" | tar -xz --strip-components 1 -C /app/code/rag_api

ENV VENV_PATH="/app/code/venv"
ENV PATH="$VENV_PATH/bin:$PATH"
RUN mkdir -p $VENV_PATH && \
    python3 -m venv $VENV_PATH && \
    source $VENV_PATH/bin/activate

RUN pip install --no-cache-dir -r requirements.lite.txt

# Download standard NLTK data, to prevent unstructured from downloading packages at runtime
ENV NLTK_DATA=/app/code/nltk_data
RUN python -m nltk.downloader -d /app/code/nltk_data punkt_tab averaged_perceptron_tagger

# Disable Unstructured analytics
ENV SCARF_NO_ANALYTICS=true


FROM base AS runner

ENV VENV_PATH="/app/code/venv"
ENV PATH="$VENV_PATH/bin:$PATH"

# Install MeiliSearch
RUN curl -L https://install.meilisearch.com | sh && \
    mv meilisearch /usr/local/bin/ && \
    chmod +x /usr/local/bin/meilisearch

COPY --from=librechat_builder --chown=cloudron:cloudron /app/code/librechat /app/code/librechat

# NLTK data path
ENV NLTK_DATA=/app/code/nltk_data
# Disable Unstructured analytics
ENV SCARF_NO_ANALYTICS=true

COPY --from=rag_api_builder --chown=cloudron:cloudron ${VENV_PATH} ${VENV_PATH}
COPY --from=rag_api_builder --chown=cloudron:cloudron /app/code/rag_api /app/code/rag_api
COPY --from=rag_api_builder --chown=cloudron:cloudron /app/code/nltk_data /app/code/nltk_data

# Setup symlinks for persistent and temporary data
RUN ln -sf /app/data/public /app/code/librechat/client/public && \
    ln -sf /app/data/logs /app/code/librechat/api/logs && \
    ln -sf /app/data/logs /app/code/librechat/logs && \
    ln -sf /app/data/data /app/code/librechat/data && \
    ln -sf /app/data/uploads /app/code/librechat/uploads && \
    ln -sf /app/data/librechat.yaml /app/code/librechat/librechat.yaml

# Add supervisor configs
COPY supervisor/* /etc/supervisor/conf.d/
RUN sed -e 's,^logfile=.*$,logfile=/run/supervisord.log,' -i /etc/supervisor/supervisord.conf

COPY start.sh default.env /app/pkg/

CMD ["/app/pkg/start.sh"]
