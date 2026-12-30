# Substituta da futurevision/aws-s3-sync, que apaga os dumps locais após o envio.
FROM alpine:3

RUN apk add --no-cache aws-cli tzdata

ARG APP_VERSION=dev
# *_CHECKSUM_*: o AWS CLI atual envia checksums que MinIO e similares antigos recusam
ENV APP_VERSION=${APP_VERSION} \
    BUCKET_PATH=/ \
    CRON_SCHEDULE="0 1 * * *" \
    PARAMS="" \
    DELETE_AFTER_UPLOAD=true \
    MOVE_PATTERNS="fullbackup_*/*.gz fullbackup_*/*.bz2 partialbackup_*/*.gz partialbackup_*/*.bz2 ????-??-??_??-??/*.gz ????-??-??_??-??/*.bz2" \
    MIN_AGE_MINUTES=60 \
    AWS_REQUEST_CHECKSUM_CALCULATION=when_required \
    AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

COPY --chmod=0555 start.sh sync.sh /

VOLUME ["/data"]
ENTRYPOINT ["/start.sh"]
