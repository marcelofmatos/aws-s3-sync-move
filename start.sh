#!/bin/sh
set -eu
echo "aws-s3-sync-move $APP_VERSION iniciando"

: "${BUCKET:?defina BUCKET}"
# Sem KEY/SECRET, o AWS CLI usa a cadeia padrão de credenciais (AWS_*, IAM role)
if [ -n "${KEY:-}" ]; then
    export AWS_ACCESS_KEY_ID="$KEY" AWS_SECRET_ACCESS_KEY="${SECRET:?defina SECRET}"
fi
if [ -n "${REGION:-}" ]; then
    export AWS_DEFAULT_REGION="$REGION"
fi

if [ "$DELETE_AFTER_UPLOAD" = "true" ]; then
    echo "Modo: mover ($MOVE_PATTERNS, com mais de $MIN_AGE_MINUTES min)"
else
    echo "Modo: copiar"
fi

if [ "${1:-}" = "now" ]; then
    exec /sync.sh
fi

echo "Agendamento: $CRON_SCHEDULE"
echo "$CRON_SCHEDULE /sync.sh > /proc/1/fd/1 2>&1" > /var/spool/cron/crontabs/root
exec crond -l 2 -f
