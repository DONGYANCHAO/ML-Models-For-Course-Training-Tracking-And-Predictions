#!/bin/bash
set -e

# ML模型平台快速启动脚本

PROJECT_NAME="ML Models Course Training Platform"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}"
echo "╔═══════════════════════════════════════════════════════════════╗"
echo "║            $PROJECT_NAME            ║"
echo "║                机器学习课程培训跟踪与预测平台                 ║"
echo "╚═══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# 检查Docker是否安装
check_docker() {
    if ! command -v docker &> /dev/null; then
        echo -e "${RED}错误: Docker 未安装，请先安装 Docker${NC}"
        exit 1
    fi
    
    if ! command -v docker-compose &> /dev/null; then
        echo -e "${RED}错误: Docker Compose 未安装，请先安装 Docker Compose${NC}"
        exit 1
    fi
    
    if ! docker info &> /dev/null; then
        echo -e "${RED}错误: Docker 服务未启动，请启动 Docker 服务${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}✓ Docker 环境检查通过${NC}"
}

# 显示菜单
show_menu() {
    echo -e "\n${YELLOW}请选择操作:${NC}"
    echo "1) 启动开发环境 (Jupyter + API)"
    echo "2) 启动完整环境 (Jupyter + API + 数据库)"
    echo "3) 仅启动API服务"
    echo "4) 仅启动Jupyter开发环境"
    echo "5) 查看服务状态"
    echo "6) 停止所有服务"
    echo "7) 执行健康检查"
    echo "8) 查看服务访问地址"
    echo "9) 清理环境（停止并删除容器）"
    echo "0) 退出"
    echo ""
}

# 启动开发环境
start_dev() {
    echo -e "${BLUE}启动开发环境...${NC}"
    cd "$BASE_DIR"
    docker-compose up -d jupyter api
    echo -e "${YELLOW}等待服务启动...${NC}"
    sleep 10
    show_urls
}

# 启动完整环境
start_full() {
    echo -e "${BLUE}启动完整环境...${NC}"
    cd "$BASE_DIR"
    docker-compose --profile database up -d
    echo -e "${YELLOW}等待服务启动...${NC}"
    sleep 15
    show_urls
}

# 仅启动API服务
start_api() {
    echo -e "${BLUE}启动API服务...${NC}"
    cd "$BASE_DIR"
    docker-compose up -d api
    echo -e "${YELLOW}等待API服务启动...${NC}"
    sleep 8
    show_urls
}

# 仅启动Jupyter
start_jupyter() {
    echo -e "${BLUE}启动Jupyter开发环境...${NC}"
    cd "$BASE_DIR"
    docker-compose up -d jupyter
    echo -e "${YELLOW}等待Jupyter启动...${NC}"
    sleep 8
    show_urls
}

# 查看状态
show_status() {
    echo -e "${BLUE}服务状态:${NC}"
    cd "$BASE_DIR"
    docker-compose ps
}

# 停止服务
stop_services() {
    echo -e "${BLUE}停止所有服务...${NC}"
    cd "$BASE_DIR"
    docker-compose stop
    echo -e "${GREEN}服务已停止${NC}"
}

# 清理环境
cleanup() {
    echo -e "${YELLOW}⚠️  此操作将停止并删除所有容器${NC}"
    read -p "确定要继续吗? (y/N): " confirm
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        echo -e "${BLUE}清理环境...${NC}"
        cd "$BASE_DIR"
        docker-compose down
        echo -e "${GREEN}环境已清理${NC}"
    else
        echo -e "${BLUE}操作已取消${NC}"
    fi
}

# 显示访问地址
show_urls() {
    echo -e "\n${GREEN}════════════════════════════════════════${NC}"
    echo -e "${GREEN}           服务访问地址                ${NC}"
    echo -e "${GREEN}════════════════════════════════════════${NC}"
    echo -e "${BLUE}Jupyter Notebook:${NC}  http://localhost:8888"
    echo -e "${BLUE}API 服务:${NC}        http://localhost:8000"
    echo -e "${BLUE}API 文档:${NC}        http://localhost:8000/docs"
    echo -e "${BLUE}Redoc 文档:${NC}      http://localhost:8000/redoc"
    echo -e "${BLUE}健康检查:${NC}        http://localhost:8000/health"
    echo -e "${BLUE}Nginx 代理:${NC}       http://localhost:80"
    echo -e "${GREEN}════════════════════════════════════════${NC}"
}

# 健康检查
run_health_check() {
    echo -e "${BLUE}执行健康检查...${NC}"
    if [[ -f "${BASE_DIR}/scripts/health_check.sh" ]]; then
        bash "${BASE_DIR}/scripts/health_check.sh" check
    else
        echo -e "${YELLOW}检查API服务...${NC}"
        if curl -f "http://localhost:8000/health" --connect-timeout 5 2>/dev/null; then
            echo -e "${GREEN}✓ API 服务运行正常${NC}"
        else
            echo -e "${RED}✗ API 服务无法访问${NC}"
        fi
        
        echo -e "${YELLOW}检查Jupyter服务...${NC}"
        if curl -f "http://localhost:8888" --connect-timeout 5 2>/dev/null; then
            echo -e "${GREEN}✓ Jupyter 服务运行正常${NC}"
        else
            echo -e "${RED}✗ Jupyter 服务无法访问${NC}"
        fi
    fi
}

# 主循环
main() {
    check_docker
    
    while true; do
        show_menu
        read -p "请输入选项 [0-9]: " choice
        echo ""
        
        case $choice in
            1) start_dev ;;
            2) start_full ;;
            3) start_api ;;
            4) start_jupyter ;;
            5) show_status ;;
            6) stop_services ;;
            7) run_health_check ;;
            8) show_urls ;;
            9) cleanup ;;
            0) echo -e "${BLUE}再见!${NC}"; exit 0 ;;
            *) echo -e "${RED}无效选项，请重新选择${NC}" ;;
        esac
        
        echo ""
        read -p "按 Enter 键继续..."
        clear
    done
}

# 如果提供了参数，直接执行对应操作
if [[ $# -gt 0 ]]; then
    case $1 in
        dev) check_docker; start_dev ;;
        full) check_docker; start_full ;;
        api) check_docker; start_api ;;
        jupyter) check_docker; start_jupyter ;;
        stop) check_docker; stop_services ;;
        status) check_docker; show_status ;;
        health) check_docker; run_health_check ;;
        urls) show_urls ;;
        clean) check_docker; cleanup ;;
        *) echo "用法: $0 [dev|full|api|jupyter|stop|status|health|urls|clean]"; exit 1 ;;
    esac
    exit 0
fi

# 否则进入交互模式
main "$@"
