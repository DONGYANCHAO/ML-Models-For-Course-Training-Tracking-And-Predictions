#!/bin/bash
set -euo pipefail

# 健康检查脚本
# 用于监控ML模型平台服务状态

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="${BASE_DIR}/logs/health"
mkdir -p "$LOG_DIR"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log() {
    local level="$1"
    local message="$2"
    local timestamp=$(date +'%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $message" | tee -a "${LOG_DIR}/health_check_$(date +'%Y%m%d').log"
}

log_info() { log "INFO" "$1"; }
log_success() { echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] [SUCCESS]${NC} $1" | tee -a "${LOG_DIR}/health_check_$(date +'%Y%m%d').log"; }
log_warn() { echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] [WARN]${NC} $1" | tee -a "${LOG_DIR}/health_check_$(date +'%Y%m%d').log"; }
log_error() { echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] [ERROR]${NC} $1" | tee -a "${LOG_DIR}/health_check_$(date +'%Y%m%d').log"; }

# 检查服务是否运行
check_service_running() {
    local service_name="$1"
    if docker ps --format '{{.Names}}' | grep -q "$service_name"; then
        return 0
    else
        return 1
    fi
}

# HTTP健康检查
check_http_health() {
    local url="$1"
    local service_name="$2"
    local timeout="${3:-10}"
    
    log_info "检查 $service_name HTTP健康状态: $url"
    
    if curl -f -s -m "$timeout" "$url" 2>/dev/null; then
        return 0
    else
        return 1
    fi
}

# 检查API端点
check_api_endpoint() {
    local endpoint="$1"
    local expected_status="${2:-200}"
    
    local status_code=$(curl -s -o /dev/null -w "%{http_code}" "$endpoint" 2>/dev/null || echo "000")
    
    if [[ "$status_code" == "$expected_status" ]]; then
        return 0
    else
        log_error "端点 $endpoint 返回状态码 $status_code (预期: $expected_status)"
        return 1
    fi
}

# 检查资源使用情况
check_resource_usage() {
    local service_name="$1"
    local cpu_threshold="${2:-80}"
    local mem_threshold="${3:-80}"
    
    if ! check_service_running "$service_name"; then
        log_error "服务 $service_name 未运行"
        return 1
    fi
    
    local stats=$(docker stats --no-stream --format "{{.CPUPerc}} {{.MemPerc}}" "$service_name" 2>/dev/null)
    if [[ -z "$stats" ]]; then
        log_warn "无法获取 $service_name 的资源使用数据"
        return 0
    fi
    
    local cpu_usage=$(echo "$stats" | awk '{print $1}' | sed 's/%//')
    local mem_usage=$(echo "$stats" | awk '{print $2}' | sed 's/%//')
    
    cpu_usage=${cpu_usage%.*}
    mem_usage=${mem_usage%.*}
    
    if (( cpu_usage > cpu_threshold )); then
        log_warn "服务 $service_name CPU使用率过高: ${cpu_usage}% (阈值: ${cpu_threshold}%)"
    fi
    
    if (( mem_usage > mem_threshold )); then
        log_warn "服务 $service_name 内存使用率过高: ${mem_usage}% (阈值: ${mem_threshold}%)"
    fi
    
    return 0
}

# 检查磁盘空间
check_disk_space() {
    local threshold="${1:-80}"
    
    local usage=$(df -h / | awk 'NR==2 {print $5}' | sed 's/%//')
    
    if (( usage > threshold )); then
        log_error "磁盘空间不足: ${usage}% (阈值: ${threshold}%)"
        return 1
    else
        log_info "磁盘空间使用: ${usage}%"
        return 0
    fi
}

# 检查数据库连接
check_database() {
    local host="$1"
    local port="$2"
    local user="$3"
    local db_name="$4"
    
    log_info "检查数据库连接: $host:$port"
    
    if command -v pg_isready &> /dev/null; then
        if PGPASSWORD="$DB_PASSWORD" pg_isready -h "$host" -p "$port" -U "$user" -d "$db_name" -t 5; then
            return 0
        else
            log_error "数据库连接失败"
            return 1
        fi
    else
        if nc -z -w5 "$host" "$port"; then
            log_info "数据库端口可连接"
            return 0
        else
            log_error "数据库端口 $port 不可达"
            return 1
        fi
    fi
}

# 重启服务
restart_service() {
    local service_name="$1"
    log_warn "尝试重启服务: $service_name"
    
    if docker restart "$service_name"; then
        log_success "服务 $service_name 已重启"
        sleep 10
        if check_service_running "$service_name"; then
            log_success "服务 $service_name 重启后运行正常"
            return 0
        fi
    fi
    
    log_error "服务 $service_name 重启失败"
    return 1
}

# 发送告警通知（示例，可集成企业微信/钉钉/邮件）
send_alert() {
    local message="$1"
    log_error "发送告警: $message"
    # 这里可以添加实际的告警逻辑
    # 例如调用企业微信机器人API
}

# 主健康检查流程
main_health_check() {
    log_info "=== 开始健康检查 ==="
    
    local overall_status=0
    local services=("ml-api-service" "ml-jupyter-dev" "ml-nginx-proxy")
    
    # 1. 检查磁盘空间
    if ! check_disk_space 80; then
        overall_status=1
    fi
    
    # 2. 检查各服务状态
    for service in "${services[@]}"; do
        if check_service_running "$service"; then
            log_success "服务 $service 运行中"
            check_resource_usage "$service" 80 80
        else
            log_error "服务 $service 未运行"
            overall_status=1
            
            # 尝试自动修复
            if [[ "$service" == "ml-api-service" ]]; then
                if restart_service "$service"; then
                    overall_status=0
                else
                    send_alert "服务 $service 异常，自动重启失败"
                fi
            fi
        fi
    done
    
    # 3. 检查API健康端点
    if check_service_running "ml-api-service"; then
        if check_http_health "http://localhost:8000/health" "API服务"; then
            log_success "API服务健康检查通过"
        else
            log_error "API服务健康检查失败"
            overall_status=1
        fi
        
        # 检查模型端点
        check_api_endpoint "http://localhost:8000/models" 200
    fi
    
    # 4. 检查Jupyter Notebook
    if check_service_running "ml-jupyter-dev"; then
        if check_http_health "http://localhost:8888" "Jupyter服务"; then
            log_success "Jupyter服务健康检查通过"
        else
            log_warn "Jupyter服务健康检查可能需要token验证"
        fi
    fi
    
    # 5. 检查Nginx代理
    if check_service_running "ml-nginx-proxy"; then
        if check_http_health "http://localhost:80/health" "Nginx代理"; then
            log_success "Nginx代理健康检查通过"
        else
            log_warn "Nginx代理健康检查失败（可能是路径配置问题）"
        fi
    fi
    
    # 6. 数据库检查（可选）
    if check_service_running "ml-postgres-db"; then
        check_database "localhost" "5432" "ml_user" "ml_training"
    fi
    
    log_info "=== 健康检查完成 ==="
    
    if [[ "$overall_status" -eq 0 ]]; then
        log_success "所有服务运行正常"
        exit 0
    else
        log_error "部分服务存在异常，请检查"
        exit 1
    fi
}

# 命令行参数处理
case "${1:-check}" in
    "check")
        main_health_check
        ;;
    "watch")
        # 持续监控模式
        interval="${2:-60}"
        log_info "启动持续监控模式，间隔 ${interval} 秒"
        while true; do
            main_health_check || true
            sleep "$interval"
            echo ""
        done
        ;;
    "restart")
        # 重启指定服务
        service_name="${2:-ml-api-service}"
        restart_service "$service_name"
        ;;
    "alert")
        # 发送测试告警
        send_alert "这是一条测试告警消息"
        ;;
    *)
        echo "使用方法: $0 [check|watch|restart|alert]"
        echo "  check    : 执行一次健康检查（默认）"
        echo "  watch [N]: 持续监控模式，每N秒检查一次（默认60秒）"
        echo "  restart [service]: 重启指定服务（默认: ml-api-service）"
        echo "  alert    : 发送测试告警"
        exit 1
        ;;
esac
