#!/bin/bash

set -eu

echo "==> Creating directories"
mkdir -p /app/data/{public,logs,uploads/temp,config,data,meili_data,rag_uploads} /run/librechat /run/meili_data

# Activate virtual environment
source /app/code/venv/bin/activate

# If first run, generate config
if [[ ! -f /app/data/env ]]; then cp /app/pkg/default.env /app/data/env; fi
if [[ ! -f /app/data/librechat.yaml ]]; then touch /app/data/librechat.yaml; fi

# If first run, generate secrets
if [[ ! -f /app/data/secrets.env ]]; then
    echo "Generating secrets for first run..."

    # Generate JWT secrets
    JWT_SECRET=$(hexdump -n 32 -v -e '/1 "%02x"' /dev/urandom)
    JWT_REFRESH_SECRET=$(hexdump -n 32 -v -e '/1 "%02x"' /dev/urandom)

    # Generate encryption keys for credentials
    CREDS_KEY=$(hexdump -n 32 -v -e '/1 "%02x"' /dev/urandom)
    CREDS_IV=$(hexdump -n 16 -v -e '/1 "%02x"' /dev/urandom)

    # Generate MeiliSearch master key
    MEILI_MASTER_KEY=$(hexdump -n 32 -v -e '/1 "%02x"' /dev/urandom)

    cat > /app/data/secrets.env <<EOL

JWT_SECRET=${JWT_SECRET}
JWT_REFRESH_SECRET=${JWT_REFRESH_SECRET}
CREDS_KEY=${CREDS_KEY}
CREDS_IV=${CREDS_IV}
MEILI_MASTER_KEY=${MEILI_MASTER_KEY}

EOL
fi

cat > /run/librechat/env <<EOF
HOST="0.0.0.0"
PORT="3080"
DOMAIN_CLIENT="https://${CLOUDRON_APP_DOMAIN}"
DOMAIN_SERVER="https://${CLOUDRON_APP_DOMAIN}"

MONGO_URI="mongodb://${CLOUDRON_MONGODB_USERNAME}:${CLOUDRON_MONGODB_PASSWORD}@${CLOUDRON_MONGODB_HOST}:${CLOUDRON_MONGODB_PORT}/${CLOUDRON_MONGODB_DATABASE}"

SEARCH=true
MEILI_HOST="http://localhost:7700"
MEILI_NO_ANALYTICS=true

RAG_API_URL="http://0.0.0.0:8000"

# RAG API config
# https://github.com/danny-avila/rag_api?tab=readme-ov-file#environment-variables
RAG_HOST=0.0.0.0
RAG_PORT=8000
RAG_UPLOAD_DIR=/app/data/rag_uploads

DATABASE_URL="postgresql://${CLOUDRON_POSTGRESQL_USERNAME}:${CLOUDRON_POSTGRESQL_PASSWORD}@${CLOUDRON_POSTGRESQL_HOST}:${CLOUDRON_POSTGRESQL_PORT}/${CLOUDRON_POSTGRESQL_DATABASE}"
VECTOR_DB_TYPE=pgvector
POSTGRES_DB="${CLOUDRON_POSTGRESQL_DATABASE}"
POSTGRES_USER="${CLOUDRON_POSTGRESQL_USERNAME}"
POSTGRES_PASSWORD="${CLOUDRON_POSTGRESQL_PASSWORD}"
DB_HOST="${CLOUDRON_POSTGRESQL_HOST}"
DB_PORT="${CLOUDRON_POSTGRESQL_PORT}"

# The name of the collection in the vector store.
COLLECTION_NAME=librechat

EOF
cat /app/data/secrets.env >> /run/librechat/env

# SMTP Configuration
cat >> /run/librechat/env <<EOF

EMAIL_HOST="${CLOUDRON_MAIL_SMTP_SERVER}"
EMAIL_PORT="${CLOUDRON_MAIL_SMTP_PORT}"
EMAIL_USERNAME="${CLOUDRON_MAIL_SMTP_USERNAME}"
EMAIL_PASSWORD="${CLOUDRON_MAIL_SMTP_PASSWORD}"
EMAIL_FROM="${CLOUDRON_MAIL_FROM}"
EMAIL_FROM_NAME="${CLOUDRON_MAIL_FROM_DISPLAY_NAME:-LibreChat}"
EMAIL_ENCRYPTION="TLS"

EOF

# OpenID Connect Settings
if [[ -n ${CLOUDRON_OIDC_ISSUER:-} ]]; then
    cat >> /run/librechat/env <<EOF

OPENID_ISSUER="${CLOUDRON_OIDC_DISCOVERY_URL}"
OPENID_CLIENT_ID=${CLOUDRON_OIDC_CLIENT_ID}
OPENID_CLIENT_SECRET=${CLOUDRON_OIDC_CLIENT_SECRET}
OPENID_SESSION_SECRET=$(hexdump -n 32 -v -e '/1 "%02x"' /dev/urandom)
OPENID_SCOPE="openid profile email"
OPENID_CALLBACK_URL="/oauth/openid/callback"
OPENID_BUTTON_LABEL="Login with ${CLOUDRON_OIDC_PROVIDER_NAME:-Cloudron}"

EOF
fi

cat /app/data/env >> /run/librechat/env
set -o allexport && source /run/librechat/env && set +o allexport

# Check meilisearch DB version and cleanup if missmatch
MEILISEARCH_VERSION=$(meilisearch --version | sed -n "s/meilisearch //p")
if [[ -f "/app/data/meili_data/VERSION" ]]; then
    DB_VERSION=$(cat /app/data/meili_data/VERSION)
    if [[ $MEILISEARCH_VERSION != $DB_VERSION ]]; then
        echo "==> Meilisearch DB version missmatch: ${MEILISEARCH_VERSION} vs ${DB_VERSION}"
        echo "==> Cleanup Meilisearch DB"
        rm -rf /app/data/meili_data/*
    fi
fi

echo "==> Changing permissions"
chown -R cloudron:cloudron /app/data /run/librechat /run/meili_data

echo "==> Starting LibreChat"
exec /usr/bin/supervisord --configuration /etc/supervisor/supervisord.conf --nodaemon -i LibreChat
