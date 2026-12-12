#!/usr/bin/env bash
# Backup e restore do stack Docker do Fluig.
# Uso:
#   ./scripts/fluig-backup.sh backup [diretorio-destino]
#   ./scripts/fluig-backup.sh restore <pasta-do-backup> --yes

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTAINERS=(fluig-app fluig-mysql fluig-adminer fluig-mail)
VOLUME_SUFFIXES=(fluig-volume fluig_deploy fluig_log mysql_data)
STACK_STOPPED=0

log() {
    printf '%s\n' "$*"
}

die() {
    printf 'Erro: %s\n' "$*" >&2
    exit 1
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "comando obrigatório não encontrado: $1"
}

container_exists() {
    docker inspect "$1" >/dev/null 2>&1
}

detect_project() {
    if [[ -n "${COMPOSE_PROJECT_NAME:-}" ]]; then
        printf '%s\n' "$COMPOSE_PROJECT_NAME"
        return
    fi

    if container_exists fluig-app; then
        local project
        project="$(docker inspect fluig-app --format '{{index .Config.Labels "com.docker.compose.project"}}')"
        if [[ -n "$project" && "$project" != "<no value>" ]]; then
            printf '%s\n' "$project"
            return
        fi
    fi

    printf '%s\n' "fluig"
}

volume_name() {
    local project="$1"
    local suffix="$2"
    printf '%s_%s\n' "$project" "$suffix"
}

stack_images() {
    local image
    for container in "${CONTAINERS[@]}"; do
        if container_exists "$container"; then
            docker inspect "$container" --format '{{.Config.Image}}'
        fi
    done | awk 'NF && !seen[$0]++'
}

wait_mysql() {
    local tries=0
    while (( tries < 40 )); do
        if docker exec fluig-mysql mysqladmin ping -h localhost --silent >/dev/null 2>&1; then
            return 0
        fi
        tries=$((tries + 1))
        sleep 3
    done
    return 1
}

start_stack() {
    local container
    for container in fluig-mysql fluig-mail fluig-adminer fluig-app; do
        if container_exists "$container"; then
            docker start "$container" >/dev/null
        fi
    done
    STACK_STOPPED=0
}

stop_stack() {
    local container
    for container in fluig-app fluig-adminer fluig-mail fluig-mysql; do
        if container_exists "$container"; then
            docker stop "$container" >/dev/null
        fi
    done
    STACK_STOPPED=1
}

restart_if_needed() {
    if (( STACK_STOPPED == 1 )); then
        log "Falha durante o backup. Tentando subir o stack novamente..."
        start_stack || true
    fi
}

dump_mysql() {
    local dest="$1"
    local root_password=""

    if [[ -f "$ROOT_DIR/.env" ]]; then
        root_password="$(awk -F= '/^MYSQL_ROOT_PASSWORD=/{print substr($0, index($0, "=") + 1)}' "$ROOT_DIR/.env")"
    fi

    [[ -n "$root_password" ]] || die "MYSQL_ROOT_PASSWORD não encontrado em $ROOT_DIR/.env"

    docker exec -e MYSQL_PWD="$root_password" fluig-mysql \
        mysqldump -u root --all-databases --single-transaction --routines --events \
        > "$dest"
}

save_images() {
    local dest_dir="$1"
    local image
    local file

    mkdir -p "$dest_dir"
    : > "$dest_dir/images.txt"

    while IFS= read -r image; do
        [[ -n "$image" ]] || continue
        file="$(printf '%s' "$image" | tr '/:' '__').tar"
        log "Salvando imagem $image"
        docker save -o "$dest_dir/$file" "$image"
        printf '%s %s\n' "$image" "$file" >> "$dest_dir/images.txt"
    done < <(stack_images)
}

archive_volumes() {
    local project="$1"
    local dest_dir="$2"
    local suffix
    local volume

    mkdir -p "$dest_dir"

    for suffix in "${VOLUME_SUFFIXES[@]}"; do
        volume="$(volume_name "$project" "$suffix")"
        docker volume inspect "$volume" >/dev/null 2>&1 || die "volume não encontrado: $volume"
        log "Compactando volume $volume"
        docker run --rm \
            -v "$volume":/source:ro \
            -v "$dest_dir":/backup \
            alpine:3.22 \
            tar czf "/backup/${suffix}.tar.gz" -C /source .
    done
}

copy_stack_files() {
    local dest_dir="$1"

    [[ -f "$ROOT_DIR/docker-compose.yml" ]] || die "docker-compose.yml não encontrado em $ROOT_DIR"
    [[ -f "$ROOT_DIR/.env" ]] || die ".env não encontrado em $ROOT_DIR"

    cp "$ROOT_DIR/docker-compose.yml" "$dest_dir/docker-compose.yml"
    cp "$ROOT_DIR/.env" "$dest_dir/.env"
}

write_manifest() {
    local dest_dir="$1"
    local project="$2"

    cat > "$dest_dir/manifest.txt" <<EOF
created_at=$(date --iso-8601=seconds)
project=$project
compose=docker-compose.yml
env=.env
mysql_dump=mysql.sql
images_dir=images
volumes_dir=volumes
containers=${CONTAINERS[*]}
volumes=${VOLUME_SUFFIXES[*]}
EOF
}

do_backup() {
    local dest_root="${1:-$ROOT_DIR/backups}"
    local project
    local stamp
    local dest_dir

    need_cmd docker
    need_cmd tar
    need_cmd awk

    project="$(detect_project)"
    stamp="$(date +%Y%m%d-%H%M%S)"
    dest_dir="${dest_root%/}/fluig-${project}-${stamp}"

    container_exists fluig-mysql || die "container fluig-mysql não encontrado"
    container_exists fluig-app || die "container fluig-app não encontrado"

    mkdir -p "$dest_dir"
    trap restart_if_needed EXIT

    log "Projeto detectado: $project"
    log "Destino: $dest_dir"

    log "Gerando dump do MySQL"
    dump_mysql "$dest_dir/mysql.sql"

    log "Parando o stack"
    stop_stack

    copy_stack_files "$dest_dir"
    save_images "$dest_dir/images"
    archive_volumes "$project" "$dest_dir/volumes"
    write_manifest "$dest_dir" "$project"

    log "Subindo o stack"
    start_stack
    trap - EXIT

    log "Backup concluído em $dest_dir"
}

load_images() {
    local images_dir="$1"
    local image
    local file

    [[ -f "$images_dir/images.txt" ]] || die "images/images.txt não encontrado"

    while read -r image file; do
        [[ -n "$image" && -n "$file" ]] || continue
        [[ -f "$images_dir/$file" ]] || die "imagem ausente no backup: $file"
        log "Carregando imagem $image"
        docker load -i "$images_dir/$file" >/dev/null
    done < "$images_dir/images.txt"
}

restore_volumes() {
    local project="$1"
    local volumes_dir="$2"
    local suffix
    local volume

    for suffix in "${VOLUME_SUFFIXES[@]}"; do
        volume="$(volume_name "$project" "$suffix")"
        [[ -f "$volumes_dir/${suffix}.tar.gz" ]] || die "volume ausente no backup: ${suffix}.tar.gz"

        if docker volume inspect "$volume" >/dev/null 2>&1; then
            log "Limpando volume $volume"
            docker run --rm -v "$volume":/target alpine:3.22 \
                sh -c 'rm -rf /target/..?* /target/.[!.]* /target/*'
        else
            log "Criando volume $volume"
            docker volume create "$volume" >/dev/null
        fi

        log "Restaurando volume $volume"
        docker run --rm \
            -v "$volume":/target \
            -v "$volumes_dir":/backup:ro \
            alpine:3.22 \
            tar xzf "/backup/${suffix}.tar.gz" -C /target
    done
}

do_restore() {
    local backup_dir="${1:-}"
    local confirm="${2:-}"
    local project

    need_cmd docker
    need_cmd tar

    [[ -n "$backup_dir" ]] || die "informe a pasta do backup"
    [[ -d "$backup_dir" ]] || die "pasta de backup não encontrada: $backup_dir"
    [[ -f "$backup_dir/manifest.txt" ]] || die "manifest.txt não encontrado em $backup_dir"
    [[ "$confirm" == "--yes" ]] || die "restore substitui os volumes atuais. Confirme com: $0 restore $backup_dir --yes"

    project="$(awk -F= '/^project=/{print $2}' "$backup_dir/manifest.txt")"
    [[ -n "$project" ]] || die "project ausente no manifest.txt"

    log "Restaurando backup de $backup_dir"
    log "Projeto: $project"

    load_images "$backup_dir/images"

    log "Parando e removendo containers atuais"
    docker compose -p "$project" --env-file "$backup_dir/.env" -f "$backup_dir/docker-compose.yml" down --remove-orphans || true
    local container
    for container in "${CONTAINERS[@]}"; do
        if container_exists "$container"; then
            docker rm -f "$container" >/dev/null
        fi
    done

    restore_volumes "$project" "$backup_dir/volumes"

    log "Subindo o stack com docker compose"
    docker compose -p "$project" --env-file "$backup_dir/.env" -f "$backup_dir/docker-compose.yml" up -d

    log "Restore concluído"
}

usage() {
    cat <<'EOF'
Uso:
  ./scripts/fluig-backup.sh backup [diretorio-destino]
  ./scripts/fluig-backup.sh restore <pasta-do-backup> --yes

backup   Para o stack, grava compose, .env, imagens, volumes e dump do MySQL, e sobe o stack de novo.
restore  Recoloca imagens e volumes e sobe o stack com docker compose. Exige --yes.
EOF
}

main() {
    local command="${1:-}"
    shift || true

    case "$command" in
        backup)
            do_backup "${1:-}"
            ;;
        restore)
            do_restore "${1:-}" "${2:-}"
            ;;
        *)
            usage
            exit 1
            ;;
    esac
}

main "$@"
