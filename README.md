# TOTVS Fluig — Docker DEV

Stack Docker para instalar e executar o **TOTVS Fluig 2.0.0** em ambiente de desenvolvimento. O repositório não contém o código da plataforma: ele automatiza o instalador Linux, o MySQL e os serviços de apoio.

Este ambiente é para laboratório local. A matriz de portabilidade da TOTVS não lista Docker como cenário homologado.

## Stack

| Serviço | Container | Função |
|---|---|---|
| Fluig | `fluig-app` | Plataforma, WildFly, RealTime, Solr e OpenOffice |
| MySQL 8.4.9 | `fluig-mysql` | Banco da aplicação |
| Adminer | `fluig-adminer` | Interface web do banco |
| Mailpit | `fluig-mail` | Captura os e-mails enviados pelo Fluig |

A imagem `fluig-base:latest` usa Ubuntu 26.04 em build multi-stage. O instalador fica só no estágio `builder`. O runtime usa a JDK empacotada pelo Fluig em `/opt/fluig/jdk-64`.

## Pré-requisitos

- Docker Engine e Docker Compose
- 8 GB a 16 GB de RAM livres no host (o compose limita o Fluig a 6 GB)
- License Server TOTVS acessível em `LS_HOST:LS_PORT`
- Instalador Linux do Fluig em `setup/installer/`, com:
  - `fluig-installer.jar`
  - `jdk-64/`
  - `packs/`
  - `wildfly-dist.zip`
  - `openoffice.zip`

Se `setup/installer/fluig-installer.jar` não existir, o build baixa o pacote `FLUIG-2.0.0-261208-LINUX64` da Central de Download da TOTVS.

O instalador não entra no Git. A pasta versionada fica só com `setup/installer/.gitkeep` quando o artefato ainda não foi copiado.

## Configuração

Copie o exemplo e ajuste o License Server:

```bash
cp .env.exemplo .env
```

Variáveis principais:

| Variável | Uso |
|---|---|
| `TZ` | Fuso dos containers |
| `INSTALL_NODE` | Instala o RealTime (`true`/`false`) |
| `INSTALL_SOLR` | Instala o Solr (`true`/`false`) |
| `SOLR_JDK` | JDK usada pelo Solr; no compose atual é `/opt/fluig/jdk-64` |
| `MYSQL_ROOT_PASSWORD` | Senha root do MySQL |
| `MYSQL_DATABASE` | Banco criado na primeira subida do MySQL |
| `FLUIG_DB_HOST` | Host do banco visto pelo Fluig; no compose é `mysql` |
| `FLUIG_DB_PORT` | Porta do MySQL na rede interna (`3306`) |
| `FLUIG_DB_NAME` / `FLUIG_DB_USER` / `FLUIG_DB_PASS` | Credenciais usadas pelo Fluig e pelo MySQL |
| `JAVA_XMS` / `JAVA_XMX` | Heap inicial e máximo da JVM |
| `LS_HOST` / `LS_PORT` | License Server |

`INSTALL_NODE`, `INSTALL_SOLR`, banco, memória e License Server entram na instalação da imagem. Depois de alterá-los, reconstrua a imagem.

O MySQL publica a porta só no host local: `127.0.0.1:3305`. Dentro da rede Docker o Fluig continua falando com `mysql:3306`.

## Build e execução

Na raiz do repositório:

```bash
docker compose build fluig
docker compose up -d
```

Para reconstruir e recriar o Fluig depois de mudar o `.env` ou o `Dockerfile`:

```bash
docker compose up -d --build --force-recreate fluig
```

Para parar o stack sem apagar volumes:

```bash
docker compose down
```

`docker compose down -v` remove banco, documentos, deploy e logs persistidos.

O Fluig espera o MySQL ficar saudável antes de iniciar. A subida completa pode levar alguns minutos.

## Backup e restore

O script `scripts/fluig-backup.sh` gera um backup completo do stack em execução, inclusive quando o deploy foi feito. Crie a pasta backup na raiz pa.

```bash
./scripts/fluig-backup.sh backup [diretorio-destino]
./scripts/fluig-backup.sh restore [diretorio-destino]/fluig-<projeto>-<data-hora> --yes
```

O backup detecta o projeto Compose pelos containers, gera o dump do MySQL, para o stack, grava `docker-compose.yml`, `.env`, imagens e volumes em `backups/`, e sobe o stack de novo.

O restore carrega as imagens, substitui os volumes do mesmo projeto e sobe o stack com `docker compose`. Sem `--yes`, o restore não altera os dados atuais.

## Acesso

| Recurso | Endereço |
|---|---|
| Fluig | http://localhost:8080 |
| Adminer | http://localhost:8081 |
| Mailpit | http://localhost:8024 |
| MySQL no host | `127.0.0.1:3305` |
| FTP | `localhost:9021` |
| RealTime | `localhost:7777` |
| Solr | http://localhost:8983 |

Login inicial:

- Usuário: `wcmadmin`
- Senha: `adm`

No assistente da empresa:

- **Diretório do volume:** `/opt/fluig-volume`
- **Servidor de e-mail:** host `mailpit`, porta `1025`

O SMTP do Mailpit na rede Docker é `1025`. No host, a mesma porta está publicada em `1024`.

No Adminer, o servidor padrão é `mysql`. Use o usuário e a senha de `FLUIG_DB_USER` e `FLUIG_DB_PASS`.

## Persistência

| Volume no compose | Caminho no container | Conteúdo |
|---|---|---|
| `fluig-volume` | `/opt/fluig-volume` | Documentos físicos |
| `fluig_deploy` | `/opt/fluig/appserver/standalone/deploy` | Artefatos publicados |
| `fluig_log` | `/opt/fluig/appserver/standalone/log` | Logs do WildFly |
| `mysql_data` | `/var/lib/mysql` | Dados do MySQL |

O Docker Compose prefixa esses nomes com o projeto. No diretório deste repositório, o volume de documentos aparece como `fluig_fluig-volume`.

O volume de documentos precisa apontar para `/opt/fluig-volume` no setup da empresa. Sem isso, os arquivos ficam fora do volume mapeado.

## O que a imagem altera na instalação

- O instalador roda em modo silencioso com `setup/config/install.conf.template` e `envsubst`.
- O `standalone.xml` passa a escutar em `<any-address/>`, para o Fluig aceitar acesso de fora do container.
- O e-mail da instalação aponta para `mailpit:1025`.
- OpenOffice fica habilitado.
- FTP fica na porta `9021`.
- Depois da instalação, a imagem final descarta o instalador, zips residuais, `jmods` da JDK, headers do Node e documentação do WildFly, CXF e OpenOffice.

`setup/.dockerignore` limita o contexto de build a `start-fluig.sh`, `config/` e `installer/`.

## Logs

```bash
docker compose logs -f fluig
docker logs -f fluig-app
```

Dentro do container, o alias `log` acompanha `/opt/fluig/appserver/standalone/log/server.log`.

O `start-fluig.sh` inicia RealTime, Indexer e WildFly, encaminha o log para o Docker e trata `SIGTERM`/`SIGINT` com parada dos serviços.

## Problemas comuns

**Fluig não conclui o setup ou a licença falha**

Confirme `LS_HOST` e `LS_PORT` no `.env` e se o License Server responde a partir do container.

**Build antigo depois de mudar variáveis**

Banco, heap, Solr, Node e License Server são gravados na instalação. Rode `docker compose build fluig` e recrie o container.

**Pouca memória**

Aumente a RAM do Docker e revise `JAVA_XMX`. O compose reserva 3 GB e limita o Fluig a 6 GB.

## Estrutura

```text
.
├── docker-compose.yml
├── .env.exemplo
├── .env
├── LICENSE
├── scripts/
│   └── fluig-backup.sh
└── setup/
    ├── Dockerfile
    ├── .dockerignore
    ├── start-fluig.sh
    ├── config/
    │   └── install.conf.template
    └── installer/
        ├── fluig-installer.jar
        ├── jdk-64/
        ├── packs/
        ├── wildfly-dist.zip
        └── openoffice.zip
```

## Customização

O template em `setup/config/install.conf.template` concentra instalação, banco MySQL, e-mail, FTP, OpenOffice, RealTime e Solr. SQL Server ou Oracle exigem outro driver e outro ajuste desse arquivo.

Memória da JVM no dia a dia também pode ser revista em `JAVA_XMS` e `JAVA_XMX`, com rebuild da imagem.

## Licença

Este repositório está sob a [GNU Lesser General Public License v3.0](https://www.gnu.org/licenses/lgpl-3.0.en.html). O Fluig, o instalador e os pacotes da TOTVS seguem a licença do produto e não fazem parte desta licença de infraestrutura.
