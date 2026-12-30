#!/bin/sh
# Move os arquivos de MOVE_PATTERNS para o S3 ou, com DELETE_AFTER_UPLOAD=false, só copia /data.
set -u
DEST="s3://$BUCKET${BUCKET_PATH%/}"

if [ "$DELETE_AFTER_UPLOAD" != "true" ]; then
    set -f # PARAMS é separado por espaços, sem expandir curingas
    # shellcheck disable=SC2086
    exec aws s3 sync /data "$DEST/" $PARAMS
fi

cd /data || exit 1
RC=0
for f in $MOVE_PATTERNS; do
    # Arquivo recente pode estar em gravação: movê-lo perderia o backup
    [ -n "$(find "/data/$f" -maxdepth 0 -type f -mmin "+$MIN_AGE_MINUTES" 2>/dev/null)" ] || continue
    set -f
    # shellcheck disable=SC2086
    if aws s3 mv "/data/$f" "$DEST/$f" --no-progress $PARAMS; then
        dir=$(dirname "/data/$f")
        [ "$dir" = /data ] || rmdir "$dir" 2>/dev/null
    else
        echo "FALHOU, mantido no disco: $f"
        RC=1
    fi
    set +f
done
exit $RC
