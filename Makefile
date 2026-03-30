# =============================================================================
# ML模型平台 Makefile
# 提供便捷的命令来管理Docker容器、部署、测试等操作
# =============================================================================

# 项目配置
PROJECT_NAME ?= ml-models-platform
ENVIRONMENT ?= dev
COMPOSE_FILE ?= docker-compose.yml
COMPOSE_PROJECT_NAME ?= $(PROJECT_NAME)-$(ENVIRONMENT)

# Docker Compose 命令
DC = docker-compose -f $(COMPOSE_FILE) -p $(COMPOSE_PROJECT_NAME)

# 加载环境变量
ifneq (,$(wildcard env/.env.$(ENVIRONMENT)))
    include env/.env.$(ENVIRONMENT)
    export
endif

# -----------------------------------------------------------------------------
# 基础命令
# -----------------------------------------------------------------------------
.PHONY: help
help: ## 显示帮助信息
	@awk 'BEGIN {FS = ":.*##"; printf "\n\033[1m$(PROJECT_NAME) 管理命令\033[0m\n\n"} /^[a-zA-Z_-]+:.*?##/ { printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

.PHONY: env
env: ## 显示当前环境配置
	@echo "环境: $(ENVIRONMENT)"
	@echo "项目名称: $(COMPOSE_PROJECT_NAME)"
	@echo "Compose文件: $(COMPOSE_FILE)"

.PHONY: create-env
create-env: ## 创建环境变量文件 (用法: make create-env ENV=prod)
	@if [ ! -f env/.env.$(ENV) ]; then \
		cp env/.env.example env/.env.$(ENV); \
		echo "已创建 env/.env.$(ENV)，请根据需要修改"; \
	else \
		echo "env/.env.$(ENV) 已存在"; \
	fi

# -----------------------------------------------------------------------------
# Docker 构建和运行
# -----------------------------------------------------------------------------
.PHONY: build
build: ## 构建Docker镜像
	$(DC) build

.PHONY: build-no-cache
build-no-cache: ## 无缓存构建Docker镜像
	$(DC) build --no-cache

.PHONY: up
up: ## 启动所有服务
	$(DC) up -d

.PHONY: up-dev
up-dev: ## 启动开发环境服务（不包含数据库）
	$(DC) up -d jupyter api

.PHONY: up-full
up-full: ## 启动所有服务（包括数据库）
	$(DC) --profile database up -d

.PHONY: down
down: ## 停止并移除所有容器
	$(DC) down

.PHONY: down-v
down-v: ## 停止并移除所有容器和数据卷
	$(DC) down -v

.PHONY: stop
stop: ## 停止所有服务
	$(DC) stop

.PHONY: restart
restart: ## 重启所有服务
	$(DC) restart

.PHONY: ps
ps: ## 查看服务状态
	$(DC) ps

.PHONY: logs
logs: ## 查看服务日志
	$(DC) logs -f --tail=100

.PHONY: logs-api
logs-api: ## 查看API服务日志
	$(DC) logs -f --tail=100 api

.PHONY: logs-jupyter
logs-jupyter: ## 查看Jupyter服务日志
	$(DC) logs -f --tail=100 jupyter

# -----------------------------------------------------------------------------
# 服务访问
# -----------------------------------------------------------------------------
.PHONY: urls
urls: ## 显示服务访问地址
	@echo "\n\033[1m服务访问地址:\033[0m"
	@echo "  Jupyter Notebook: http://localhost:8888"
	@echo "  API服务: http://localhost:8000"
	@echo "  API文档: http://localhost:8000/docs"
	@echo "  API红文档: http://localhost:8000/redoc"
	@echo "  Nginx代理: http://localhost:80"

.PHONY: open-api
open-api: ## 打开API文档
	@which xdg-open > /dev/null && xdg-open http://localhost:8000/docs || open http://localhost:8000/docs

.PHONY: open-jupyter
open-jupyter: ## 打开Jupyter Notebook
	@which xdg-open > /dev/null && xdg-open http://localhost:8888 || open http://localhost:8888

# -----------------------------------------------------------------------------
# 部署相关
# -----------------------------------------------------------------------------
.PHONY: deploy
deploy: ## 部署服务 (用法: make deploy ENV=prod TYPE=blue-green)
	@bash scripts/deploy.sh -e $(ENVIRONMENT) -t $(TYPE) -a deploy

.PHONY: deploy-dev
deploy-dev: ## 部署到开发环境
	@bash scripts/deploy.sh -e dev -t standard -a deploy

.PHONY: deploy-prod
deploy-prod: ## 部署到生产环境（蓝绿部署）
	@bash scripts/deploy.sh -e prod -t blue-green -a deploy

.PHONY: rollback
rollback: ## 回滚服务 (用法: make rollback ENV=prod VER=v0.9.5)
	@bash scripts/deploy.sh -e $(ENVIRONMENT) -a rollback -r $(VER)

.PHONY: status
status: ## 查看服务状态
	@bash scripts/deploy.sh -e $(ENVIRONMENT) -a status

.PHONY: health
health: ## 执行健康检查
	@bash scripts/health_check.sh check

.PHONY: health-watch
health-watch: ## 持续监控健康状态
	@bash scripts/health_check.sh watch

.PHONY: rollback-service
rollback-service: ## 服务级回滚 (用法: make rollback-service SVC=ml-api-service)
	@bash scripts/rollback.sh -e $(ENVIRONMENT) -t service -s $(SVC)

.PHONY: rollback-version
rollback-version: ## 版本级回滚 (用法: make rollback-version VER=v0.9.5)
	@bash scripts/rollback.sh -e $(ENVIRONMENT) -t version -v $(VER)

# -----------------------------------------------------------------------------
# 开发和测试
# -----------------------------------------------------------------------------
.PHONY: shell
shell: ## 进入API服务容器
	$(DC) exec api bash

.PHONY: shell-jupyter
shell-jupyter: ## 进入Jupyter服务容器
	$(DC) exec jupyter bash

.PHONY: install
install: ## 安装Python依赖
	pip install -r requirements.txt -i https://pypi.tuna.tsinghua.edu.cn/simple

.PHONY: train
train: ## 运行模型训练（示例）
	@echo "运行模型训练..."
	@# 这里可以添加实际的训练命令
	@# python scripts/train_model.py --model-type training_success --data data/training.csv

.PHONY: test
test: ## 运行测试
	@echo "运行API健康检查测试..."
	@curl -f http://localhost:8000/health && echo "\nAPI健康检查通过" || echo "\nAPI健康检查失败"

.PHONY: test-api
test-api: ## 测试API端点
	@echo "测试预测端点..."
	@curl -X POST "http://localhost:8000/predict/training-success" \
		-H "Content-Type: application/json" \
		-d '{"employee_id": "E001", "course_id": "ML001", "department": "IT", "prior_training_count": 2, "performance_score": 85.5, "training_hours": 40}' \
		&& echo ""

# -----------------------------------------------------------------------------
# 数据和备份
# -----------------------------------------------------------------------------
.PHONY: backup
backup: ## 创建备份
	@mkdir -p backups
	@echo "创建备份..."
	@bash -c "tar -czf backups/backup_$(shell date +%Y%m%d_%H%M%S).tar.gz --exclude='backups' --exclude='.git' --exclude='__pycache__' ."
	@echo "备份完成"

.PHONY: clean
clean: ## 清理临时文件和日志
	@echo "清理临时文件..."
	@find . -type f -name "*.pyc" -delete
	@find . -type d -name "__pycache__" -delete
	@find . -type f -name ".DS_Store" -delete
	@rm -rf .pytest_cache/
	@rm -rf .ipynb_checkpoints/
	@echo "清理完成"

.PHONY: clean-logs
clean-logs: ## 清理日志文件
	@echo "清理日志文件..."
	@rm -rf logs/*
	@mkdir -p logs/training logs/health logs/rollback
	@echo "日志清理完成"

# -----------------------------------------------------------------------------
# 数据库操作
# -----------------------------------------------------------------------------
.PHONY: db-up
db-up: ## 启动数据库服务
	$(DC) --profile database up -d db

.PHONY: db-shell
db-shell: ## 进入数据库命令行
	$(DC) exec db psql -U ml_user -d ml_training

.PHONY: db-migrate
db-migrate: ## 执行数据库迁移
	@echo "执行数据库迁移..."
	@# 这里可以添加实际的迁移命令
	@# python -m alembic upgrade head

.PHONY: db-backup
db-backup: ## 备份数据库
	@mkdir -p backups/db
	@$(DC) exec db pg_dump -U ml_user ml_training > backups/db/db_backup_$(shell date +%Y%m%d_%H%M%S).sql
	@echo "数据库备份完成"

# -----------------------------------------------------------------------------
# 镜像管理
# -----------------------------------------------------------------------------
.PHONY: images
images: ## 列出项目相关镜像
	docker images | grep $(PROJECT_NAME)

.PHONY: clean-images
clean-images: ## 清理无用镜像
	docker image prune -f

.PHONY: rmi-none
rmi-none: ## 删除所有none镜像
	docker images | grep "<none>" | awk '{print $$3}' | xargs docker rmi -f 2>/dev/null || true

.PHONY: pull-base
pull-base: ## 拉取最新基础镜像
	docker pull python:3.8-slim
	docker pull nginx:alpine
	docker pull postgres:13-alpine
