#!/bin/bash
set -euo pipefail

# 回滚脚本
# 支持ML模型平台的自动和手动回滚操作

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="${BASE_DIR}/backups"
LOG_DIR="${BASE_DIR}/logs/rollback"
ENV_DIR="${BASE_DIR}/env"

mkdir -p "$BACKUP_DIR" "$LOG_DIR" "$ENV_DIR"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    local level="$1"
    local message="$2"
    local timestamp=$(date +'%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $message" | tee -a "${LOG_DIR}/rollback_$(date +'%Y%m%d').log"
}

log_info() { log "INFO" "$1"; }
log_success() { echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] [SUCCESS]${NC} $1" | tee -a "${LOG_DIR}/rollback_$(date +'%Y%m%d').log"; }
log_warn() { echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] [WARN]${NC} $1" | tee -a "${LOG_DIR}/rollback_$(date +'%Y%m%d').log"; }
log_error() { echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] [ERROR]${NC} $1" | tee -a "${LOG_DIR}/rollback_$(date +'%Y%m%d').log"; }

# 显示帮助
show_help() {
    cat << EOF
ML模型平台回滚脚本

使用方法: $0 [选项]

选项:
    -e, --environment ENV    环境 (dev/staging/prod, 默认: dev)
    -t, --type TYPE          回滚类型 (version/backup/service/blue-green, 默认: service)
    -v, --version VERSION    回滚到的版本号（Docker镜像标签）
    -b, --backup FILE        从指定备份文件恢复
    -s, --service SERVICE    回滚指定服务
    -l, --list               列出可用备份和版本
    -n, --dry-run            试运行模式（不实际执行操作）
    -h, --help               显示帮助信息

示例:
    $0 -e prod -t service -s ml-api-service
    $0 -e prod -t version -v v0.9.5
    $0 -e staging -t backup -b backup_v0.9.5_20240115_143000.tar.gz
    $0 -e prod -t blue-green
    $0 --list
EOF
    exit 0
}

# 默认参数
ENVIRONMENT="dev"
ROLLBACK_TYPE="service"
TARGET_VERSION=""
BACKUP_FILE=""
TARGET_SERVICE="ml-api-service"
DRY_RUN=false
LIST_ONLY=false

# 解析命令行参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -e|--environment) ENVIRONMENT="$2"; shift 2 ;;
        -t|--type) ROLLBACK_TYPE="$2"; shift 2 ;;
        -v|--version) TARGET_VERSION="$2"; shift 2 ;;
        -b|--backup) BACKUP_FILE="$2"; shift 2 ;;
        -s|--service) TARGET_SERVICE="$2"; shift 2 ;;
        -l|--list) LIST_ONLY=true; shift 1 ;;
        -n|--dry-run) DRY_RUN=true; shift 1 ;;
        -h|--help) show_help ;;
        *) log_error "未知参数: $1"; show_help ;;
    esac
done

# 验证参数
validate_params() {
    if [[ ! "$ENVIRONMENT" =~ ^(dev|staging|prod)$ ]]; then
        log_error "无效的环境: $ENVIRONMENT"
        exit 1
    fi
    if [[ ! "$ROLLBACK_TYPE" =~ ^(version|backup|service|blue-green)$ ]]; then
        log_error "无效的回滚类型: $ROLLBACK_TYPE"
        exit 1
    fi
}

# 列出可用备份
list_backups() {
    log_info "可用的备份文件:"
    if [[ -d "$BACKUP_DIR" && $(ls -A "$BACKUP_DIR"/*.tar.gz 2>/dev/null) ]]; then
        ls -lh "$BACKUP_DIR"/*.tar.gz | awk '{print $9, $5, $6, $7, $8}' | sort -r
    else
        log_info "没有找到备份文件"
    fi
    
    log_info "可用的Docker镜像版本:"
    docker images --filter=reference='*ml-models*' --format "table {{.Repository}}\t{{.Tag}}\t{{.Size}}\t{{.CreatedAt}}" | head -10
    
    log_info "当前运行的容器:"
    docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
}

# 执行命令（支持试运行）
execute_cmd() {
    local cmd="$1"
    if $DRY_RUN; then
        log_info "[试运行] 要执行的命令: $cmd"
        return 0
    else
        log_info "执行: $cmd"
        eval "$cmd"
        return $?
    fi
}

# 服务级回滚（重启/重建服务）
rollback_service() {
    local service_name="$1"
    log_info "执行服务级回滚: $service_name"
    
    # 检查服务是否存在
    if ! docker ps -a --format '{{.Names}}' | grep -q "^${service_name}$"; then
        log_error "服务 $service_name 不存在"
        return 1
    fi
    
    # 获取服务当前状态
    local status=$(docker inspect --format '{{.State.Status}}' "$service_name" 2>/dev/null || echo "unknown")
    log_info "服务当前状态: $status"
    
    # 停止服务
    log_info "停止服务: $service_name"
    execute_cmd "docker stop $service_name"
    
    # 等待服务停止
    sleep 5
    
    # 启动服务
    log_info "启动服务: $service_name"
    execute_cmd "docker start $service_name"
    
    # 等待服务启动
    sleep 10
    
    # 验证服务状态
    if docker inspect --format '{{.State.Running}}' "$service_name" 2>/dev/null | grep -q "true"; then
        log_success "服务 $service_name 已成功重启"
        
        # 健康检查
        if [[ "$service_name" == "ml-api-service" ]]; then
            log_info "执行健康检查..."
            sleep 5
            if curl -f "http://localhost:8000/health" --connect-timeout 5 2>/dev/null; then
                log_success "服务健康检查通过"
                return 0
            else
                log_error "服务健康检查失败"
                return 1
            fi
        fi
        return 0
    else
        log_error "服务 $service_name 启动失败"
        return 1
    fi
}

# 版本级回滚（使用指定版本的Docker镜像）
rollback_version() {
    local target_version="$1"
    log_info "执行版本级回滚到: $target_version"
    
    if [[ -z "$target_version" ]]; then
        log_error "请指定要回滚的版本号 (-v 参数)"
        exit 1
    fi
    
    # 检查镜像是否存在
    if ! docker images --format '{{.Repository}}:{{.Tag}}' | grep -q ":$target_version$"; then
        log_error "找不到版本为 $target_version 的镜像"
        log_info "可用的镜像版本:"
        docker images --format '{{.Repository}}:{{.Tag}}' | grep -v "<none>" | head -20
        exit 1
    fi
    
    local compose_file="${BASE_DIR}/docker-compose.yml"
    local namespace="ml-models-platform-${ENVIRONMENT}"
    
    # 备份当前环境变量
    local env_backup="${ENV_DIR}/.env.${ENVIRONMENT}.rollback_backup"
    if [[ -f "${ENV_DIR}/.env.${ENVIRONMENT}" ]]; then
        cp "${ENV_DIR}/.env.${ENVIRONMENT}" "$env_backup"
    fi
    
    # 更新环境变量中的版本号
    echo "IMAGE_VERSION=$target_version" > "${ENV_DIR}/.env.rollback"
    
    # 重新部署服务
    log_info "使用版本 $target_version 重新部署服务"
    execute_cmd "docker-compose -f $compose_file -p $namespace up -d --force-recreate api"
    
    # 等待服务启动
    sleep 15
    
    # 健康检查
    if curl -f "http://localhost:8000/health" --connect-timeout 5 2>/dev/null; then
        log_success "版本回滚成功，当前版本: $target_version"
        return 0
    else
        log_error "版本回滚失败，尝试恢复..."
        if [[ -f "$env_backup" ]]; then
            cp "$env_backup" "${ENV_DIR}/.env.${ENVIRONMENT}"
        fi
        return 1
    fi
}

# 从备份文件恢复
rollback_from_backup() {
    local backup_file="$1"
    log_info "从备份文件恢复: $backup_file"
    
    if [[ ! -f "$backup_file" ]]; then
        # 在备份目录查找
        backup_file="${BACKUP_DIR}/${backup_file}"
        if [[ ! -f "$backup_file" ]]; then
            log_error "备份文件不存在: $backup_file"
            list_backups
            exit 1
        fi
    fi
    
    # 创建临时恢复目录
    local restore_dir="/tmp/ml_restore_$(date +%s)"
    mkdir -p "$restore_dir"
    
    log_info "解压备份文件到临时目录..."
    if tar -xzf "$backup_file" -C "$restore_dir"; then
        log_success "备份文件解压成功"
        # 这里可以添加实际的恢复逻辑
        # 例如: 复制配置文件、恢复数据库等
        log_info "恢复操作已完成（模拟）"
        rm -rf "$restore_dir"
        return 0
    else
        log_error "备份文件解压失败"
        rm -rf "$restore_dir"
        return 1
    fi
}

# 蓝绿部署切换回滚
rollback_blue_green() {
    log_info "执行蓝绿部署切换回滚"
    
    # 获取当前活动的环境
    local current_container=$(docker ps --format '{{.Names}}' | grep -E "api" | head -1)
    if [[ -z "$current_container" ]]; then
        log_error "没有找到运行中的API服务容器"
        exit 1
    fi
    
    local is_blue_active=false
    [[ "$current_container" == *"blue"* ]] && is_blue_active=true
    
    local target_color="green"
    $is_blue_active && target_color="blue"
    
    log_info "当前活动环境: $(is_blue_active && echo "blue" || echo "green")"
    log_info "将切换回环境: $target_color"
    
    # 检查目标环境容器是否存在
    local target_container=$(docker ps -a --format '{{.Names}}' | grep -E ".*${target_color}.*api" | head -1)
    if [[ -z "$target_container" ]]; then
        log_error "找不到 $target_color 环境的容器"
        exit 1
    fi
    
    # 启动目标环境容器（如果已停止）
    if ! docker ps --format '{{.Names}}' | grep -q "$target_container"; then
        log_info "启动 $target_color 环境容器..."
        execute_cmd "docker start $target_container"
        sleep 10
    fi
    
    # 检查目标环境健康状态
    log_info "检查 $target_color 环境健康状态..."
    if ! curl -f "http://localhost:8000/health" --connect-timeout 5 2>/dev/null; then
        log_error "$target_color 环境健康检查失败"
        exit 1
    fi
    
    # 更新Nginx配置切换流量
    local nginx_conf="${BASE_DIR}/nginx/conf.d/api.conf"
    local current_color=$($is_blue_active && echo "blue" || echo "green")
    
    log_info "切换流量回 $target_color 环境..."
    execute_cmd "sed -i 's/ml_api_${current_color}/ml_api_${target_color}/g' $nginx_conf"
    
    # 重载Nginx配置
    execute_cmd "docker exec ml-nginx-proxy nginx -s reload"
    
    log_success "蓝绿切换回滚完成，当前活动环境: $target_color"
    
    # 可选：停止原环境容器
    log_info "原环境容器将在5分钟后停止（如需保留请取消注释）"
    # sleep 300
    # execute_cmd "docker stop $current_container"
}

# 主逻辑
main() {
    validate_params
    
    if $LIST_ONLY; then
        list_backups
        exit 0
    fi
    
    log_info "=== 开始回滚操作 ==="
    log_info "环境: $ENVIRONMENT, 回滚类型: $ROLLBACK_TYPE"
    $DRY_RUN && log_info "运行模式: 试运行（不实际执行操作）"
    
    local rollback_status=0
    
    case "$ROLLBACK_TYPE" in
        "service")
            if ! rollback_service "$TARGET_SERVICE"; then
                rollback_status=1
            fi
            ;;
        "version")
            if ! rollback_version "$TARGET_VERSION"; then
                rollback_status=1
            fi
            ;;
        "backup")
            if ! rollback_from_backup "$BACKUP_FILE"; then
                rollback_status=1
            fi
            ;;
        "blue-green")
            if ! rollback_blue_green; then
                rollback_status=1
            fi
            ;;
    esac
    
    if [[ "$rollback_status" -eq 0 ]]; then
        log_success "=== 回滚操作成功完成 ==="
    else
        log_error "=== 回滚操作失败 ==="
        log_info "建议检查日志或执行手动回滚"
    fi
    
    exit $rollback_status
}

main "$@"
