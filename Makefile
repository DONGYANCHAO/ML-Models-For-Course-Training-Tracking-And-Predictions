# ============================================
# ML课程培训跟踪与预测项目 - Makefile
# ============================================

.PHONY: help build up down restart logs status clean deploy rollback

# 默认环境
ENV ?= dev
TAG ?= latest

# 颜色定义
BLUE := \033[36m
GREEN := \033[32m
YELLOW := \033[33m
RED := \033[31m
NC := \033[0m

help: ## 显示帮助信息
	@echo "$(BLUE)ML课程培训跟踪与预测项目 - 可用命令$(NC)"
	@echo "=========================================="
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "$(GREEN)%-20s$(NC) %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# ============================================
# Docker 操作
# ============================================
build: ## 构建Docker镜像
	@echo "$(BLUE)构建Docker镜像...$(NC)"
	docker-compose --env-file .env.$(ENV) build

up: ## 启动服务
	@echo "$(GREEN)启动服务...$(NC)"
	docker-compose --env-file .env.$(ENV) up -d

down: ## 停止服务
	@echo "$(YELLOW)停止服务...$(NC)"
	docker-compose --env-file .env.$(ENV) down

restart: ## 重启服务
	@echo "$(YELLOW)重启服务...$(NC)"
	docker-compose --env-file .env.$(ENV) restart

logs: ## 查看日志
	@echo "$(BLUE)查看日志...$(NC)"
	docker-compose --env-file .env.$(ENV) logs -f --tail=100

status: ## 查看服务状态
	@echo "$(BLUE)查看服务状态...$(NC)"
	docker-compose --env-file .env.$(ENV) ps

stats: ## 查看资源使用统计
	@echo "$(BLUE)查看资源使用...$(NC)"
	docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}"

# ============================================
# 部署操作
# ============================================
deploy: ## 部署到指定环境 (ENV=dev|staging|prod)
	@echo "$(GREEN)部署到 $(ENV) 环境...$(NC)"
	bash deploy.sh -e $(ENV) -t $(TAG) deploy

deploy-bg: ## 蓝绿部署 (ENV=prod)
	@echo "$(GREEN)执行蓝绿部署到 $(ENV) 环境...$(NC)"
	bash deploy.sh -e $(ENV) -t $(TAG) -b deploy

rollback: ## 回滚到上一个版本
	@echo "$(YELLOW)回滚 $(ENV) 环境...$(NC)"
	bash deploy.sh -e $(ENV) rollback

health-check: ## 执行健康检查
	@echo "$(BLUE)执行健康检查...$(NC)"
	bash deploy.sh -e $(ENV) health-check

backup: ## 备份当前版本
	@echo "$(BLUE)备份当前版本...$(NC)"
	bash deploy.sh -e $(ENV) backup

# ============================================
# 环境管理
# ============================================
init-dev: ## 初始化开发环境
	@echo "$(GREEN)初始化开发环境...$(NC)"
	cp -n .env.example .env.dev 2>/dev/null || true
	$(MAKE) build ENV=dev
	$(MAKE) up ENV=dev

init-staging: ## 初始化测试环境
	@echo "$(GREEN)初始化测试环境...$(NC)"
	cp -n .env.example .env.staging 2>/dev/null || true
	$(MAKE) build ENV=staging
	$(MAKE) up ENV=staging

init-prod: ## 初始化生产环境
	@echo "$(GREEN)初始化生产环境...$(NC)"
	cp -n .env.example .env.prod 2>/dev/null || true
	@echo "$(YELLOW)请编辑 .env.prod 文件配置生产环境参数$(NC)"

# ============================================
# 数据库操作
# ============================================
db-migrate: ## 执行数据库迁移
	@echo "$(BLUE)执行数据库迁移...$(NC)"
	docker-compose --env-file .env.$(ENV) exec postgres psql -U mluser -d ml_training -f /docker-entrypoint-initdb.d/01-init-database.sql

db-backup: ## 备份数据库
	@echo "$(BLUE)备份数据库...$(NC)"
	@mkdir -p backups
	docker-compose --env-file .env.$(ENV) exec postgres pg_dump -U mluser -d ml_training > backups/db_backup_$(shell date +%Y%m%d_%H%M%S).sql

db-restore: ## 恢复数据库 (FILE=备份文件路径)
	@echo "$(YELLOW)恢复数据库...$(NC)"
	@if [ -z "$(FILE)" ]; then echo "$(RED)请指定 FILE 参数$(NC)"; exit 1; fi
	docker-compose --env-file .env.$(ENV) exec -T postgres psql -U mluser -d ml_training < $(FILE)

db-shell: ## 进入数据库命令行
	@echo "$(BLUE)进入数据库命令行...$(NC)"
	docker-compose --env-file .env.$(ENV) exec postgres psql -U mluser -d ml_training

# ============================================
# 服务特定操作
# ============================================
jupyter: ## 进入Jupyter Notebook
	@echo "$(BLUE)Jupyter Notebook地址: http://localhost:8888$(NC)"
	docker-compose --env-file .env.$(ENV) logs jupyter | grep -E "http://.*:8888.*token=" || true

api-shell: ## 进入API服务Shell
	@echo "$(BLUE)进入API服务Shell...$(NC)"
	docker-compose --env-file .env.$(ENV) exec api /bin/bash

jupyter-shell: ## 进入Jupyter服务Shell
	@echo "$(BLUE)进入Jupyter服务Shell...$(NC)"
	docker-compose --env-file .env.$(ENV) exec jupyter /bin/bash

# ============================================
# 清理操作
# ============================================
clean: ## 停止服务并清理容器
	@echo "$(YELLOW)清理容器...$(NC)"
	docker-compose --env-file .env.$(ENV) down -v --remove-orphans

clean-all: ## 清理所有资源（包括镜像和卷）
	@echo "$(RED)清理所有资源...$(NC)"
	docker-compose --env-file .env.$(ENV) down -v --remove-orphans --rmi all
	docker volume prune -f
	docker network prune -f

prune: ## 清理未使用的Docker资源
	@echo "$(YELLOW)清理未使用的Docker资源...$(NC)"
	docker system prune -af --volumes

# ============================================
# 测试操作
# ============================================
test: ## 运行测试
	@echo "$(BLUE)运行测试...$(NC)"
	docker-compose --env-file .env.$(ENV) exec api python -m pytest tests/ -v

test-api: ## 测试API接口
	@echo "$(BLUE)测试API接口...$(NC)"
	curl -s http://localhost:8000/health | jq . || echo "API健康检查失败"

# ============================================
# 监控操作
# ============================================
monitoring-up: ## 启动监控服务
	@echo "$(GREEN)启动监控服务...$(NC)"
	docker-compose --env-file .env.$(ENV) --profile monitoring up -d

monitoring-down: ## 停止监控服务
	@echo "$(YELLOW)停止监控服务...$(NC)"
	docker-compose --env-file .env.$(ENV) --profile monitoring down

# ============================================
# 实用工具
# ============================================
pip-update: ## 更新Python依赖
	@echo "$(BLUE)更新Python依赖...$(NC)"
	docker-compose --env-file .env.$(ENV) exec api pip install --upgrade -r requirements.txt

docker-pull: ## 拉取最新镜像
	@echo "$(BLUE)拉取最新镜像...$(NC)"
	docker-compose --env-file .env.$(ENV) pull

shell-%: ## 进入指定服务的Shell (例如: make shell-api)
	@echo "$(BLUE)进入 $* 服务Shell...$(NC)"
	docker-compose --env-file .env.$(ENV) exec $* /bin/bash
