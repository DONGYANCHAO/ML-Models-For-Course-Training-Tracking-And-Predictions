#!/bin/bash
# ============================================
# ML课程培训跟踪与预测项目 - 自动化部署脚本
# 支持多环境部署、健康检查、回滚机制、蓝绿部署
# ============================================

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 脚本路径
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_NAME="ml-training"
BACKUP_DIR="${SCRIPT_DIR}/backups"
LOG_DIR="${SCRIPT_DIR}/logs"

# 默认配置
ENV="dev"
ACTION="deploy"
TAG="latest"
BLUE_GREEN=false
SKIP_HEALTH_CHECK=false
SKIP_DB_MIGRATION=false

# ============================================
# 日志函数
# ============================================
log_info() {
    echo -e "${BLUE}[INFO]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1"
}

# ============================================
# 帮助信息
# ============================================
show_help() {
    cat << EOF
ML课程培训跟踪与预测项目 - 自动化部署脚本

用法: ./deploy.sh [选项] [命令]

命令:
    deploy          部署应用 (默认)
    rollback        回滚到上一个版本
    status          查看服务状态
    logs            查看日志
    stop            停止服务
    restart         重启服务
    health-check    执行健康检查
    backup          备份数据
    clean           清理资源

选项:
    -e, --env               部署环境 (dev|staging|prod) [默认: dev]
    -t, --tag               镜像标签 [默认: latest]
    -b, --blue-green        启用蓝绿部署
    -s, --skip-health       跳过健康检查
    -m, --skip-migration    跳过数据库迁移
    -h, --help              显示帮助信息

示例:
    ./deploy.sh -e prod deploy                    # 生产环境部署
    ./deploy.sh -e staging -t v1.2.0 deploy       # 指定版本部署
    ./deploy.sh -e prod -b deploy                 # 蓝绿部署
    ./deploy.sh -e prod rollback                  # 回滚
    ./deploy.sh -e prod status                    # 查看状态
EOF
}

# ============================================
# 参数解析
# ============================================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -e|--env)
                ENV="$2"
                shift 2
                ;;
            -t|--tag)
                TAG="$2"
                shift 2
                ;;
            -b|--blue-green)
                BLUE_GREEN=true
                shift
                ;;
            -s|--skip-health)
                SKIP_HEALTH_CHECK=true
                shift
                ;;
            -m|--skip-migration)
                SKIP_DB_MIGRATION=true
                shift
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            deploy|rollback|status|logs|stop|restart|health-check|backup|clean)
                ACTION="$1"
                shift
                ;;
            *)
                log_error "未知参数: $1"
                show_help
                exit 1
                ;;
        esac
    done
}

# ============================================
# 环境验证
# ============================================
validate_env() {
    log_info "验证环境配置..."
    
    # 检查Docker
    if ! command -v docker &> /dev/null; then
        log_error "Docker未安装"
        exit 1
    fi
    
    # 检查Docker Compose
    if ! command -v docker-compose &> /dev/null; then
        log_error "Docker Compose未安装"
        exit 1
    fi
    
    # 检查环境变量文件
    if [[ ! -f "${SCRIPT_DIR}/.env.${ENV}" ]]; then
        if [[ -f "${SCRIPT_DIR}/.env" ]]; then
            log_warn "使用默认.env文件"
            cp "${SCRIPT_DIR}/.env" "${SCRIPT_DIR}/.env.${ENV}"
        else
            log_warn "创建默认环境配置文件"
            cp "${SCRIPT_DIR}/.env.example" "${SCRIPT_DIR}/.env.${ENV}"
        fi
    fi
    
    # 加载环境变量
    set -a
    source "${SCRIPT_DIR}/.env.${ENV}"
    set +a
    
    # 验证环境值
    if [[ ! "$ENV" =~ ^(dev|staging|prod)$ ]]; then
        log_error "无效的环境: $ENV. 必须是 dev, staging, 或 prod"
        exit 1
    fi
    
    log_success "环境验证通过"
}

# ============================================
# 创建必要目录
# ============================================
setup_directories() {
    log_info "创建必要目录..."
    
    mkdir -p "${BACKUP_DIR}"
    mkdir -p "${LOG_DIR}"
    mkdir -p "${SCRIPT_DIR}/models"
    mkdir -p "${SCRIPT_DIR}/api"
    
    log_success "目录创建完成"
}

# ============================================
# 备份当前版本
# ============================================
backup_current() {
    log_info "备份当前版本..."
    
    local backup_name="${PROJECT_NAME}_${ENV}_$(date +%Y%m%d_%H%M%S)"
    local backup_path="${BACKUP_DIR}/${backup_name}"
    
    mkdir -p "${backup_path}"
    
    # 备份docker-compose配置
    cp "${SCRIPT_DIR}/docker-compose.yml" "${backup_path}/"
    
    # 备份环境变量
    if [[ -f "${SCRIPT_DIR}/.env.${ENV}" ]]; then
        cp "${SCRIPT_DIR}/.env.${ENV}" "${backup_path}/"
    fi
    
    # 备份当前运行的镜像标签
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" ps -q | while read -r container_id; do
        if [[ -n "$container_id" ]]; then
            local image=$(docker inspect --format='{{.Config.Image}}' "$container_id")
            echo "$image" >> "${backup_path}/images.txt"
        fi
    done
    
    # 数据库备份
    if [[ "$SKIP_DB_MIGRATION" == false ]]; then
        backup_database "${backup_path}"
    fi
    
    # 记录当前版本
    echo "${TAG}" > "${SCRIPT_DIR}/.current_version_${ENV}"
    echo "${backup_name}" > "${SCRIPT_DIR}/.last_backup_${ENV}"
    
    log_success "备份完成: ${backup_path}"
}

# ============================================
# 数据库备份
# ============================================
backup_database() {
    local backup_path="$1"
    log_info "备份数据库..."
    
    local db_container=$(docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" ps -q postgres 2>/dev/null || true)
    
    if [[ -n "$db_container" ]]; then
        docker exec "$db_container" pg_dump -U "${DB_USER:-mluser}" -d "${DB_NAME:-ml_training}" > "${backup_path}/database.sql" || {
            log_warn "数据库备份失败，继续部署..."
        }
    else
        log_warn "数据库容器未运行，跳过数据库备份"
    fi
}

# ============================================
# 数据库迁移
# ============================================
run_migrations() {
    if [[ "$SKIP_DB_MIGRATION" == true ]]; then
        log_warn "跳过数据库迁移"
        return 0
    fi
    
    log_info "执行数据库迁移..."
    
    # 等待数据库就绪
    local retries=30
    local wait_time=2
    
    while [[ $retries -gt 0 ]]; do
        if docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" exec -T postgres pg_isready -U "${DB_USER:-mluser}" > /dev/null 2>&1; then
            log_success "数据库已就绪"
            break
        fi
        
        log_info "等待数据库就绪... ($retries 次重试剩余)"
        sleep $wait_time
        ((retries--))
    done
    
    if [[ $retries -eq 0 ]]; then
        log_error "数据库连接超时"
        return 1
    fi
    
    # 执行迁移脚本
    if [[ -d "${SCRIPT_DIR}/migrations" ]]; then
        for migration in "${SCRIPT_DIR}/migrations"/*.sql; do
            if [[ -f "$migration" ]]; then
                log_info "执行迁移: $(basename "$migration")"
                docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" exec -T postgres psql -U "${DB_USER:-mluser}" -d "${DB_NAME:-ml_training}" < "$migration" || {
                    log_error "迁移失败: $(basename "$migration")"
                    return 1
                }
            fi
        done
    fi
    
    log_success "数据库迁移完成"
}

# ============================================
# 健康检查
# ============================================
health_check() {
    if [[ "$SKIP_HEALTH_CHECK" == true ]]; then
        log_warn "跳过健康检查"
        return 0
    fi
    
    log_info "执行健康检查..."
    
    local services=("api" "jupyter" "postgres" "redis")
    local failed=0
    
    for service in "${services[@]}"; do
        log_info "检查服务: $service"
        
        local container_id=$(docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" ps -q "$service" 2>/dev/null || true)
        
        if [[ -z "$container_id" ]]; then
            log_error "服务未运行: $service"
            ((failed++))
            continue
        fi
        
        # 检查容器健康状态
        local health_status=$(docker inspect --format='{{.State.Health.Status}}' "$container_id" 2>/dev/null || echo "none")
        
        if [[ "$health_status" == "healthy" ]] || [[ "$health_status" == "none" ]]; then
            log_success "服务健康: $service"
        else
            log_error "服务不健康: $service (状态: $health_status)"
            ((failed++))
        fi
        
        # 特定服务检查
        case $service in
            api)
                local api_port="${API_PORT:-8000}"
                if ! curl -sf "http://localhost:${api_port}/health" > /dev/null 2>&1; then
                    log_error "API健康端点无响应"
                    ((failed++))
                fi
                ;;
            jupyter)
                local jupyter_port="${JUPYTER_PORT:-8888}"
                if ! curl -sf "http://localhost:${jupyter_port}/api" > /dev/null 2>&1; then
                    log_error "Jupyter API无响应"
                    ((failed++))
                fi
                ;;
        esac
    done
    
    if [[ $failed -gt 0 ]]; then
        log_error "健康检查失败: $failed 个服务异常"
        return 1
    fi
    
    log_success "所有健康检查通过"
    return 0
}

# ============================================
# 蓝绿部署
# ============================================
blue_green_deploy() {
    log_info "开始蓝绿部署..."
    
    local current_color=$(cat "${SCRIPT_DIR}/.deployment_color_${ENV}" 2>/dev/null || echo "blue")
    local new_color
    
    if [[ "$current_color" == "blue" ]]; then
        new_color="green"
    else
        new_color="blue"
    fi
    
    log_info "当前环境: $current_color, 部署到: $new_color"
    
    # 部署到新环境
    export DEPLOYMENT_COLOR=$new_color
    export COMPOSE_PROJECT_NAME="${PROJECT_NAME}_${new_color}"
    
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" pull
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" up -d
    
    # 等待服务就绪
    log_info "等待新环境就绪..."
    sleep 30
    
    # 健康检查
    if health_check; then
        log_success "新环境健康检查通过"
        
        # 切换流量
        echo "$new_color" > "${SCRIPT_DIR}/.deployment_color_${ENV}"
        
        # 停止旧环境
        export COMPOSE_PROJECT_NAME="${PROJECT_NAME}_${current_color}"
        docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" down || true
        
        log_success "蓝绿部署完成，当前环境: $new_color"
    else
        log_error "新环境健康检查失败，回滚..."
        
        # 停止新环境
        export COMPOSE_PROJECT_NAME="${PROJECT_NAME}_${new_color}"
        docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" down
        
        exit 1
    fi
}

# ============================================
# 标准部署
# ============================================
standard_deploy() {
    log_info "开始标准部署到 $ENV 环境..."
    
    # 拉取最新镜像
    log_info "拉取最新镜像..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" pull
    
    # 构建镜像
    log_info "构建镜像..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" build --no-cache
    
    # 停止旧服务
    log_info "停止旧服务..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" down --remove-orphans
    
    # 启动新服务
    log_info "启动新服务..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" up -d
    
    # 等待服务启动
    log_info "等待服务启动..."
    sleep 20
    
    # 数据库迁移
    run_migrations
    
    # 健康检查
    if ! health_check; then
        log_error "健康检查失败，执行回滚..."
        rollback
        exit 1
    fi
    
    log_success "部署完成"
}

# ============================================
# 回滚
# ============================================
rollback() {
    log_info "开始回滚..."
    
    local last_backup=$(cat "${SCRIPT_DIR}/.last_backup_${ENV}" 2>/dev/null || true)
    
    if [[ -z "$last_backup" ]]; then
        log_error "没有找到备份记录"
        exit 1
    fi
    
    local backup_path="${BACKUP_DIR}/${last_backup}"
    
    if [[ ! -d "$backup_path" ]]; then
        log_error "备份目录不存在: $backup_path"
        exit 1
    fi
    
    log_info "回滚到备份: $last_backup"
    
    # 停止当前服务
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" down
    
    # 恢复docker-compose配置
    if [[ -f "${backup_path}/docker-compose.yml" ]]; then
        cp "${backup_path}/docker-compose.yml" "${SCRIPT_DIR}/"
    fi
    
    # 恢复环境变量
    if [[ -f "${backup_path}/.env.${ENV}" ]]; then
        cp "${backup_path}/.env.${ENV}" "${SCRIPT_DIR}/"
    fi
    
    # 恢复数据库
    if [[ -f "${backup_path}/database.sql" ]]; then
        log_info "恢复数据库..."
        docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" up -d postgres
        sleep 10
        docker exec -i $(docker-compose ps -q postgres) psql -U "${DB_USER:-mluser}" -d "${DB_NAME:-ml_training}" < "${backup_path}/database.sql"
    fi
    
    # 重新启动服务
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" up -d
    
    log_success "回滚完成"
}

# ============================================
# 查看状态
# ============================================
show_status() {
    log_info "查看服务状态..."
    
    echo -e "\n${BLUE}=== 容器状态 ===${NC}"
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" ps
    
    echo -e "\n${BLUE}=== 资源使用 ===${NC}"
    docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}\t{{.BlockIO}}"
}

# ============================================
# 查看日志
# ============================================
show_logs() {
    log_info "查看日志..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" logs -f --tail=100
}

# ============================================
# 停止服务
# ============================================
stop_services() {
    log_info "停止服务..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" down
    log_success "服务已停止"
}

# ============================================
# 重启服务
# ============================================
restart_services() {
    log_info "重启服务..."
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" restart
    sleep 10
    health_check
    log_success "服务已重启"
}

# ============================================
# 清理资源
# ============================================
cleanup() {
    log_info "清理资源..."
    
    # 停止服务
    docker-compose -f "${SCRIPT_DIR}/docker-compose.yml" --env-file "${SCRIPT_DIR}/.env.${ENV}" down -v
    
    # 清理未使用的镜像
    docker image prune -af --filter "label=project=${PROJECT_NAME}"
    
    # 清理未使用的卷
    docker volume prune -f
    
    log_success "清理完成"
}

# ============================================
# 主函数
# ============================================
main() {
    parse_args "$@"
    
    log_info "============================================"
    log_info "ML课程培训跟踪与预测项目 - 部署脚本"
    log_info "环境: $ENV"
    log_info "操作: $ACTION"
    log_info "标签: $TAG"
    log_info "蓝绿部署: $BLUE_GREEN"
    log_info "============================================"
    
    validate_env
    setup_directories
    
    case $ACTION in
        deploy)
            backup_current
            if [[ "$BLUE_GREEN" == true ]]; then
                blue_green_deploy
            else
                standard_deploy
            fi
            ;;
        rollback)
            rollback
            ;;
        status)
            show_status
            ;;
        logs)
            show_logs
            ;;
        stop)
            stop_services
            ;;
        restart)
            restart_services
            ;;
        health-check)
            health_check
            ;;
        backup)
            backup_current
            ;;
        clean)
            cleanup
            ;;
        *)
            log_error "未知操作: $ACTION"
            show_help
            exit 1
            ;;
    esac
}

# 执行主函数
main "$@"
