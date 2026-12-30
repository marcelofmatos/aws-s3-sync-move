# aws-s3-sync-move

Envia os arquivos de backup de `/data` para o S3 (ou MinIO) em horário agendado e **apaga do disco os que
foram enviados**.

Substitui a `futurevision/aws-s3-sync` usando as mesmas variáveis. Para só copiar `/data` inteiro, como a
original, defina `DELETE_AFTER_UPLOAD=false`.

```
ghcr.io/marcelofmatos/aws-s3-sync-move:latest
```

## Arquitetura

```mermaid
flowchart LR
    app["Aplicação<br/>gera os dumps"] -->|grava| vol[("Volume de backups")]
    vol -->|"montado em /data"| img["aws-s3-sync-move<br/>crond + AWS CLI"]
    img -->|HTTPS| s3(["Bucket S3 ou MinIO"])
```

## Fluxo

```mermaid
flowchart TD
    cron["cron (CRON_SCHEDULE) ou comando now"] --> modo{"DELETE_AFTER_UPLOAD<br/>é true?"}
    modo -->|não| sync["aws s3 sync<br/>copia tudo, não apaga nada"]
    modo -->|sim| lista["Lista os arquivos de MOVE_PATTERNS"]
    lista --> idade{"Modificado há mais de<br/>MIN_AGE_MINUTES?"}
    idade -->|não| fica["Fica no disco"]
    idade -->|sim| mv["aws s3 mv"]
    mv --> ok{"Upload concluído?"}
    ok -->|sim| apaga["Apaga do disco e remove<br/>a pasta se ficou vazia"]
    ok -->|não| falhou["Mantém no disco e loga FALHOU,<br/>tenta na próxima execução"]
```

## Variáveis

| Variável | Padrão | Uso |
|---|---|---|
| `BUCKET` | obrigatória | nome do bucket |
| `KEY`, `SECRET` | vazio | credencial. Sem elas, vale a cadeia padrão do AWS CLI (`AWS_*`, IAM role) |
| `REGION` | vazio | região do bucket |
| `BUCKET_PATH` | `/` | prefixo no bucket, começando com `/` |
| `CRON_SCHEDULE` | `0 1 * * *` | agendamento |
| `TZ` | UTC | fuso do agendamento |
| `PARAMS` | vazio | parâmetros extras do `aws s3`, separados por espaço, **sem aspas internas** |
| `DELETE_AFTER_UPLOAD` | `true` | `true` move os arquivos de `MOVE_PATTERNS`. `false` copia `/data` inteiro e não apaga nada |
| `MOVE_PATTERNS` | dumps do LigeroSmart | padrões relativos a `/data`, separados por espaço |
| `MIN_AGE_MINUTES` | `60` | idade mínima para mover, evita pegar arquivo em gravação |

O padrão de `MOVE_PATTERNS` é `.gz` e `.bz2` em `fullbackup_*/`, `partialbackup_*/` e nas pastas
`AAAA-MM-DD_HH-MM/` criadas pelo `backup.pl`. Definir a variável **substitui** o padrão. No modo mover,
**só** esses arquivos são enviados. O resto de `/data` é ignorado.

## Uso

Veja o [docker-compose.yml](docker-compose.yml). Para executar uma vez e sair, use o comando `now`.

### Trocar a futurevision/aws-s3-sync numa stack

- Se o serviço monta **só** o volume de backups: troque a imagem e tire o `:ro` do volume. Com `:ro`, o
  arquivo é enviado mas não pode ser apagado, e vai de novo a cada execução.
- Se ele monta os dados da aplicação: defina `DELETE_AFTER_UPLOAD: "false"` ao trocar a imagem e crie um
  segundo serviço para o volume de backups. **Sem isso, os dados da aplicação deixam de ser enviados.**

Até a versão 1.x, o padrão era `false`.

No modo mover, o bucket vira a **única cópia**: teste uma restauração antes de confiar nele.

A original aceita `PARAMS: '--exclude "var/tmp"'`, mas as aspas viram parte do padrão e o filtro nunca casa.
Aqui é igual: escreva `--exclude var/tmp/*`.

## Testes

```bash
docker build -t aws-s3-sync-move:test . && sh tests/run.sh
```

Sobem um S3 simulado e verificam cópia, falha de envio, remoção, checksum e cron.

## Versões

O workflow **Release and build** (Actions → Run workflow) testa, incrementa a versão SemVer, cria a release e
publica a imagem com as tags `x.y.z`, `x.y`, `x` e `latest`. A versão aparece na primeira linha do log.
