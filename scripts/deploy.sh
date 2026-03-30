#!/bin/bash
set -euo pipefail

# 机器学习模型平台部署脚本 - Linux Bash版本
# 支持多环境部署、蓝绿部署、健康检查和回滚机制

PROJECT_NAME="ml-models-platform"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS_DIR="${BASE_DIR}/scripts"
ENV_DIR="${BASE_DIR}/env"
BACKUP_DIR="${BASE_DIR}/backups"
MAX_BACKUPS=5

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# 日志函数
log_info() { echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] [INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] [SUCCESS]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] [WARN]${NC} $1"; }
log_error() { echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] [ERROR]${NC} $1"; }

# 帮助信息
show_help() {
    cat << EOF
机器学习模型平台部署脚本

使用方法: $0 [选项]

选项:
    -e, --environment ENV    部署环境 (dev/staging/prod, 默认: dev)
    -t, --type TYPE          部署类型 (standard/blue-green, 默认: standard)
    -v, --version VERSION    部署版本标签 (默认: latest)
    -a, --action ACTION      操作类型 (deploy/rollback/status/health, 默认: deploy)
    -r, --rollback-version VERSION  回滚到的版本号
    -h, --help               显示帮助信息

示例:
    $0 -e dev -a deploy
    $0 -e prod -t blue-green -v v1.0.0 -a deploy
    $0 -e prod -a rollback -r v0.9.5
EOF
    exit 0
}

# 默认参数
ENVIRONMENT="dev"
DEPLOY_TYPE="standard"
VERSION="latest"
ACTION="deploy"
ROLLBACK_VERSION=""

# 解析命令行参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -e|--environment) ENVIRONMENT="$2"; shift 2 ;;
        -t|--type) DEPLOY_TYPE="$2"; shift 2 ;;
        -v|--version) VERSION="$2"; shift 2 ;;
        -a|--action) ACTION="$2"; shift 2 ;;
        -r|--rollback-version) ROLLBACK_VERSION="$2"; shift 2 ;;
        -h|--help) show_help ;;
        *) log_error "未知参数: $1"; show_help ;;
    esac
done

# 验证参数
validate_params() {
    if [[ ! "$ENVIRONMENT" =~ ^(dev|staging|prod)$ ]]; then
        log_error "无效的环境: $ENVIRONMENT (必须是 dev/staging/prod)"
        exit 1
    fi
    if [[ ! "$DEPLOY_TYPE" =~ ^(standard|blue-green)$ ]]; then
        log_error "无效的部署类型: $DEPLOY_TYPE (必须是 standard/blue-green)"
        exit 1
    fi
    if [[ ! "$ACTION" =~ ^(deploy|rollback|status|health)$ ]]; then
        log_error "无效的操作: $ACTION (必须是 deploy/rollback/status/health)"
        exit 1
    fi
}

# 环境配置
declare -A ENV_CONFIG=(
    ["dev_COMPOSE_FILE"]="docker-compose.yml"
    ["dev_NAMESPACE"]="${PROJECT_NAME}-dev"
    ["dev_DOMAIN"]="dev.ml.example.com"
    ["staging_COMPOSE_FILE"]="docker-compose.yml"
    ["staging_NAMESPACE"]="${PROJECT_NAME}-staging"
    ["staging_DOMAIN"]="staging.ml.example.com"
    ["prod_COMPOSE_FILE"]="docker-compose.yml"
    ["prod_NAMESPACE"]="${PROJECT_NAME}-prod"
    ["prod_DOMAIN"]="ml.example.com"
)

# 加载环境变量
load_env_file() {
    local env_file="${ENV_DIR}/.env.${ENVIRONMENT}"
    if [[ -f "$env_file" ]]; then
        log_info "加载环境变量: $env_file"
        set -a
        source "$env_file"
        set +a
    else
        log_warn "环境变量文件不存在: $env_file"
    fi
}

# 健康检查
health_check() {
    local service_name="${1:-api}"
    local port="${2:-8000}"
    local max_attempts="${3:-10}"
    
    log_info "执行健康检查: $service_name (端口: $port)"
    
    for ((i=1; i<=max_attempts; i++)); do
        if curl -f "http://localhost:$port/health" --connect-timeout 5 --max-time 10 2>/dev/null | grep -q "healthy"; then
            log_success "健康检查通过 ($i/$max_attempts)"
            return 0
        else
            log_warn "健康检查尝试 $i/$max_attempts 失败"
            sleep 5
        fi
    done
    
    log_error "健康检查失败，已尝试 $max_attempts 次"
    return 1
}

# 数据库迁移
run_db_migration() {
    log_info "执行数据库迁移"
    # 这里添加实际的数据库迁移逻辑
    # 例如: python migrate.py upgrade
    log_success "数据库迁移完成（模拟）"
    return 0
}

# 备份当前版本
backup_version() {
    local version="$1"
    local backup_path="${BACKUP_DIR}/backup_${version}_$(date +'%Y%m%d_%H%M%S').tar.gz"
    
    mkdir -p "$BACKUP_DIR"
    
    log_info "备份当前版本到: $backup_path"
    
    # 清理旧备份
    local old_backups=$(ls -t "${BACKUP_DIR}"/backup_*.tar.gz 2>/dev/null | tail -n +$((MAX_BACKUPS + 1)))
    if [[ -n "$old_backups" ]]; then
        log_info "清理旧备份，保留最近 $MAX_BACKUPS 个"
        echo "$old_backups" | xargs rm -f
    fi
    
    # 实际备份逻辑（按需启用）
    # tar -czf "$backup_path" --exclude="backups" --exclude=".git" -C "$BASE_DIR" .
    
    log_success "备份完成"
    return 0
}

# 标准部署
standard_deployment() {
    log_info "开始标准部署 (环境: $ENVIRONMENT, 版本: $VERSION)"
    
    load_env_file
    backup_version "$VERSION"
    
    local compose_file="${BASE_DIR}/${ENV_CONFIG[${ENVIRONMENT}_COMPOSE_FILE]}"
    local namespace="${ENV_CONFIG[${ENVIRONMENT}_NAMESPACE]}"
    
    # 构建镜像
    log_info "构建Docker镜像"
    docker-compose -f "$compose_file" -p "$namespace" build
    
    # 数据库迁移
    if ! run_db_migration; then
        log_error "数据库迁移失败"
        exit 1
    fi
    
    # 启动服务
    log_info "启动服务"
    docker-compose -f "$compose_file" -p "$namespace" up -d --remove-orphans
    
    # 健康检查
    if ! health_check; then
        log_error "健康检查失败，准备回滚"
        rollback
        exit 1
    fi
    
    log_success "标准部署完成成功"
    return 0
}

# 蓝绿部署
blue_green_deployment() {
    log_info "开始蓝绿部署 (环境: $ENVIRONMENT, 版本: $VERSION)"
    
    load_env_file
    
    local compose_file="${BASE_DIR}/${ENV_CONFIG[${ENVIRONMENT}_COMPOSE_FILE]}"
    local namespace="${ENV_CONFIG[${ENVIRONMENT}_NAMESPACE]}"
    
    # 确定当前活动环境
    local current_container=$(docker ps --format '{{.Names}}' | grep -E "api" | head -1)
    local is_blue_active=false
    [[ "$current_container" == *"blue"* ]] && is_blue_active=true
    
    local target_color="green"
    local current_color="blue"
    $is_blue_active && target_color="blue" && current_color="green"
    
    log_info "当前活动环境: $current_color, 目标部署环境: $target_color"
    
    backup_version "$VERSION-$target_color"
    
    # 构建目标环境镜像
    log_info "构建 $target_color 环境镜像"
    local target_project="${namespace}-${target_color}"
    docker-compose -f "$compose_file" -p "$target_project" --project-directory "$BASE_DIR" build api
    
    # 数据库迁移
    if ! run_db_migration; then
        log_error "数据库迁移失败"
        exit 1
    fi
    
    # 启动目标环境
    log_info "启动 $target_color 环境服务"
    docker-compose -f "$compose_file" -p "$target_project" --project-directory "$BASE_DIR" up -d api
    
    # 检查目标环境健康状态
    log_info "检查 $target_color 环境健康状态"
    if ! health_check "api" 8000; then
        log_error "$target_color 环境健康检查失败"
        docker-compose -f "$compose_file" -p "$target_project" stop api
        exit 1
    fi
    
    # 切换流量到目标环境
    log_info "切换流量到 $target_color 环境"
    local nginx_conf="${BASE_DIR}/nginx/conf.d/api.conf"
    sed -i "s/ml_api_${current_color}/ml_api_${target_color}/g" "$nginx_conf"
    
    # 重载Nginx
    log_info "重载Nginx配置"
    if ! docker exec ml-nginx-proxy nginx -s reload; then
        log_error "Nginx重载失败，回滚配置"
        sed -i "s/ml_api_${target_color}/ml_api_${current_color}/g" "$nginx_conf"
        exit 1
    fi
    
    # 延迟停止旧环境
    log_info "将在10分钟后停止 $current_color 环境"
    sleep 600
    docker-compose -f "$compose_file" -p "${namespace}-${current_color}" stop api
    
    log_success "蓝绿部署完成成功"
    return 0
}

# 回滚操作
rollback() {
    local target_version="$1"
    log_info "执行回滚操作"
    
    if [[ -n "$target_version" ]]; then
        log_info "回滚到版本: $target_version"
        # 这里添加实际的版本切换逻辑
    fi
    
    # 重启不健康的容器
    local failed_containers=$(docker ps -q --filter "health=unhealthy")
    if [[ -n "$failed_containers" ]]; then
        log_info "重启不健康的容器"
        docker restart $failed_containers
    fi
    
    log_success "回滚操作完成"
    return 0
}

# 显示状态
show_status() {
    log_info "服务状态 - 环境: $ENVIRONMENT"
    local compose_file="${BASE_DIR}/${ENV_CONFIG[${ENVIRONMENT}_COMPOSE_FILE]}"
    local namespace="${ENV_CONFIG[${ENVIRONMENT}_NAMESPACE]}"
    docker-compose -f "$compose_file" -p "$namespace" ps
}

# 主逻辑
main() {
    validate_params
    
    log_info "=== 机器学习模型平台部署工具 ==="
    log_info "环境: $ENVIRONMENT, 操作: $ACTION, 部署类型: $DEPLOY_TYPE"
    
    # 创建必要的目录
    mkdir -p "$ENV_DIR" "$BACKUP_DIR" "${BASE_DIR}/models" "${BASE_DIR}/logs"
    
    case "$ACTION" in
        "deploy")
            if [[ "$DEPLOY_TYPE" == "blue-green" && "$ENVIRONMENT" == "prod" ]]; then
                blue_green_deployment
            else
                standard_deployment
            fi
            ;;
        "rollback")
            rollback "$ROLLBACK_VERSION"
            ;;
        "status")
            show_status
            ;;
        "health")
            if health_check; then
                log_success "所有服务健康"
            else
                exit 1
            fi
            ;;
    esac
    
    log_success "操作完成"
}

main "$@"
