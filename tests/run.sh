#!/bin/sh
# Testes de ponta a ponta contra um S3 simulado (moto). Precisa só do docker:
#   docker build -t aws-s3-sync-move:test . && sh tests/run.sh
set -u
IMG=${IMG:-aws-s3-sync-move:test}
ID=s3move-test-$$
PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); echo "ok   - $1"; }
nok() { FAIL=$((FAIL + 1)); echo "FAIL - $1"; echo "$OUT" | tail -n 5 | sed 's/^/       /'; }
check() { D=$1; shift; if "$@"; then ok "$D"; else nok "$D"; fi; }

cleanup() {
    docker rm -f "$ID-s3" "$ID-cron" >/dev/null 2>&1
    docker volume rm "$ID-data" >/dev/null 2>&1
    docker network rm "$ID" >/dev/null 2>&1
}
trap cleanup EXIT

# Executa a imagem com o volume e o S3 de teste. Uso: run_img [opções docker --] comando
AWS_ARGS="-e KEY=test -e SECRET=test -e REGION=us-east-1 -e BUCKET_PATH=/bkp"
S3_PARAMS="--endpoint-url http://$ID-s3:5000"
sync_now() {
    # shellcheck disable=SC2086
    OUT=$(docker run --rm --network "$ID" -v "$ID-data:/data" $AWS_ARGS \
        -e BUCKET=teste -e PARAMS="$S3_PARAMS" "$@" "$IMG" now 2>&1)
    RC=$?
}
in_data() { docker run --rm -v "$ID-data:/data" --entrypoint sh "$IMG" -c "$1"; }
exists() { in_data "test -e '/data/$1'"; }
missing() { ! exists "$1"; }
s3() {
    docker run --rm --network "$ID" -e AWS_ACCESS_KEY_ID=test -e AWS_SECRET_ACCESS_KEY=test \
        -e AWS_DEFAULT_REGION=us-east-1 --entrypoint aws "$IMG" \
        --endpoint-url "http://$ID-s3:5000" "$@"
}
s3_has() { s3 s3 ls "s3://teste/bkp/$1" >/dev/null; }
s3_lacks() { ! s3_has "$1"; }

docker network create "$ID" >/dev/null
docker volume create "$ID-data" >/dev/null
docker run -d --name "$ID-s3" --network "$ID" motoserver/moto:latest >/dev/null
i=0
until s3 s3 mb s3://teste >/dev/null 2>&1; do
    i=$((i + 1))
    [ "$i" -lt 30 ] || { echo "S3 de teste não subiu"; exit 1; }
    sleep 1
done

FULL=fullbackup_2026-01-01_01-00
PART=partialbackup_2026-01-02_01-00
MANUAL=2026-01-03_01-00 # pasta criada pelo backup.pl, sem prefixo
in_data "
    mkdir -p /data/$FULL/tmp /data/$PART /data/$MANUAL /data/Kernel
    echo a > /data/$MANUAL/Application.tar.gz
    echo a > /data/$MANUAL/DatabaseBackup.sql.bz2
    head -c 20000000 /dev/urandom > /data/$FULL/Application.tar.gz
    echo a > /data/$FULL/DatabaseBackup.sql.bz2
    echo a > /data/$FULL/tmp/anexo.gz
    echo a > /data/$PART/DatabaseBackup.sql.gz
    echo a > /data/Kernel/Config.pm
    echo a > /data/Kernel/solto.gz
    find /data -type f -exec touch -d '2026-01-01 01:00:00' {} +
    echo a > /data/$PART/Application.tar.gz"
SUM=$(in_data "md5sum < /data/$FULL/Application.tar.gz")

# --- DELETE_AFTER_UPLOAD=false: mesmo comportamento da futurevision/aws-s3-sync, só copia
sync_now -e DELETE_AFTER_UPLOAD=false
check "copiar: termina com sucesso" [ "$RC" -eq 0 ]
check "copiar: envia tudo" s3_has Kernel/Config.pm
check "copiar: não apaga o dump" exists "$FULL/Application.tar.gz"
check "versão é a primeira linha do log" [ "$(echo "$OUT" | head -n 1)" = "aws-s3-sync-move dev iniciando" ]
s3 s3 rm --recursive s3://teste/ >/dev/null

# --- Falha no envio não apaga
sync_now -e DELETE_AFTER_UPLOAD=true -e BUCKET=inexistente
check "falha: código de saída diferente de zero" [ "$RC" -ne 0 ]
check "falha: mantém o dump no disco" exists "$FULL/Application.tar.gz"

# --- Padrão: move os dumps
sync_now
check "move: termina com sucesso" [ "$RC" -eq 0 ]
check "move: apaga o .gz enviado" missing "$FULL/Application.tar.gz"
check "move: apaga o .bz2 enviado" missing "$FULL/DatabaseBackup.sql.bz2"
check "move: apaga os dumps do backup.pl e a pasta" missing "$MANUAL"
check "move: envia os dumps do backup.pl" s3_has "$MANUAL/DatabaseBackup.sql.bz2"
check "move: conteúdo íntegro no S3" \
    [ "$(s3 s3 cp "s3://teste/bkp/$FULL/Application.tar.gz" - | md5sum)" = "$SUM" ]
check "move: não toca em arquivo recente" exists "$PART/Application.tar.gz"
check "move: não toca em tmp/" exists "$FULL/tmp/anexo.gz"
check "move: não toca fora das pastas de backup" exists Kernel/solto.gz
check "move: não envia o que está fora dos padrões" s3_lacks Kernel/

# --- Idade mínima configurável e remoção da pasta vazia
in_data "touch -d '2026-01-01 01:00:00' /data/$PART/Application.tar.gz"
sync_now -e DELETE_AFTER_UPLOAD=true
check "move: remove a pasta que ficou vazia" missing "$PART"

# --- Padrões configuráveis
sync_now -e DELETE_AFTER_UPLOAD=true -e MOVE_PATTERNS='Kernel/*.gz'
check "MOVE_PATTERNS: move o que foi pedido" missing Kernel/solto.gz
check "MOVE_PATTERNS: preserva o resto" exists Kernel/Config.pm

# --- Cron
in_data "mkdir -p /data/$PART; echo a > /data/$PART/cron.gz; touch -d '2026-01-01 01:00:00' /data/$PART/cron.gz"
# shellcheck disable=SC2086
docker run -d --name "$ID-cron" --network "$ID" -v "$ID-data:/data" $AWS_ARGS -e BUCKET=teste \
    -e PARAMS="$S3_PARAMS" -e DELETE_AFTER_UPLOAD=true -e CRON_SCHEDULE='* * * * *' "$IMG" >/dev/null
i=0
while [ "$i" -lt 40 ] && exists "$PART/cron.gz"; do i=$((i + 1)); sleep 2; done
OUT=$(docker logs "$ID-cron" 2>&1)
check "cron: dispara e move" missing "$PART/cron.gz"
check "cron: saída aparece no log do container" sh -c "docker logs $ID-cron 2>&1 | grep -q 'move:.*cron.gz'"

echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
