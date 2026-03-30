# 机器学习课程培训跟踪与预测平台 - 部署指南

## 📁 项目结构

```
ML-Models-For-Course-Training-Tracking-And-Predictions/
├── 🐳 Docker 配置
│   ├── Dockerfile.train              # Jupyter模型训练环境镜像
│   ├── Dockerfile.api                # FastAPI模型服务镜像
│   ├── docker-compose.yml            # Docker服务编排
│   ├── pip.conf                      # Python国内镜像源配置
│   └── .docker/daemon.json           # Docker国内镜像源配置
│
├── 🔧 环境配置
│   ├── env/
│   │   ├── .env.example              # 环境变量模板
│   │   └── .env.dev                  # 开发环境配置
│
├── 📜 部署脚本
│   ├── scripts/
│   │   ├── deploy.ps1               # PowerShell部署脚本 (Windows)
│   │   ├── deploy.sh                # Bash部署脚本 (Linux/macOS)
│   │   ├── health_check.sh          # 健康检查脚本
│   │   └── rollback.sh              # 回滚脚本
│
├── 🌐 Nginx配置
│   ├── nginx/
│   │   ├── nginx.conf               # Nginx主配置
│   │   └── conf.d/
│   │       └── api.conf             # API反向代理配置（支持蓝绿部署）
│
├── 🚀 API服务
│   ├── api/
│   │   └── main.py                  # FastAPI应用入口
│
├── 📊 模型模块
│   ├── NLP_Remark_Analysis/         # NLP情感分析模型
│   ├── NLP_Transformer_Sentiment/   # Transformer情感分析模型
│   ├── bench_predictor/             # Bench预测模型
│   ├── training_complition_success_predict/ # 培训完成预测
│   ├── training_module_assist/      # 培训辅助推荐
│   ├── training_module_delay_predictor/     # 培训延迟预测
│   └── training_success_predictor/  # 培训成功预测
│
├── 📈 数据目录
│   ├── models/                      # 训练好的模型存储
│   ├── logs/                        # 日志目录
│   │   ├── health/
│   │   ├── training/
│   │   └── rollback/
│   └── backups/                     # 备份目录
│
├── 🛠️ 工具配置
│   ├── Makefile                     # 项目管理Makefile
│   ├── start.sh                     # 快速启动脚本
│   └── requirements.txt             # Python依赖
```

## 🚀 快速开始

### 方法一：使用快速启动脚本（推荐）

```bash
# Linux/macOS
chmod +x start.sh
./start.sh

# 或直接指定环境
./start.sh dev      # 启动开发环境
./start.sh full     # 启动完整环境（含数据库）
./start.sh api      # 仅启动API服务
./start.sh jupyter  # 仅启动Jupyter
```

### 方法二：使用Docker Compose

```bash
# 构建并启动所有服务
docker-compose up -d

# 启动特定服务
docker-compose up -d jupyter api

# 启动含数据库的完整环境
docker-compose --profile database up -d

# 查看服务状态
docker-compose ps

# 查看日志
docker-compose logs -f
```

### 方法三：使用Makefile

```bash
# 查看帮助
make help

# 启动开发环境
make up-dev

# 启动完整环境
make up-full

# 构建镜像
make build

# 查看服务状态
make ps

# 查看访问地址
make urls
```

## 🌐 服务访问地址

| 服务 | 地址 | 说明 |
|------|------|------|
| Jupyter Notebook | http://localhost:8888 | 模型开发环境 |
| API 服务 | http://localhost:8000 | 模型预测API |
| API 文档 | http://localhost:8000/docs | Swagger交互式文档 |
| Redoc 文档 | http://localhost:8000/redoc | ReDoc文档 |
| 健康检查 | http://localhost:8000/health | 服务健康状态 |
| Nginx 代理 | http://localhost:80 | 反向代理入口 |

## 📋 API使用示例

### 1. 健康检查

```bash
curl http://localhost:8000/health
```

响应:
```json
{"status": "healthy", "service": "ml-models-api"}
```

### 2. 培训成功预测

```bash
curl -X POST "http://localhost:8000/predict/training-success" \
  -H "Content-Type: application/json" \
  -d '{
    "employee_id": "E001",
    "course_id": "ML001",
    "department": "IT",
    "prior_training_count": 2,
    "performance_score": 85.5,
    "training_hours": 40
  }'
```

### 3. 培训延迟预测

```bash
curl -X POST "http://localhost:8000/predict/delay" \
  -H "Content-Type: application/json" \
  -d '{
    "employee_id": "E001",
    "course_id": "ML001",
    "department": "IT",
    "prior_training_count": 2,
    "performance_score": 85.5,
    "training_hours": 40
  }'
```

### 4. 培训推荐

```bash
curl -X POST "http://localhost:8000/recommend" \
  -H "Content-Type: application/json" \
  -d '{
    "employee_id": "E001",
    "department": "IT",
    "skills": ["Python", "数据分析"]
  }'
```

## 🔄 部署流程

### 多环境部署

```bash
# 部署到开发环境
./scripts/deploy.sh -e dev -a deploy

# 部署到测试环境
./scripts/deploy.sh -e staging -a deploy

# 生产环境蓝绿部署
./scripts/deploy.sh -e prod -t blue-green -a deploy
```

### 蓝绿部署流程

1. 构建新版本镜像（绿色环境）
2. 启动绿色环境服务
3. 执行健康检查
4. 切换Nginx流量到绿色环境
5. 延迟停止蓝色环境（10分钟后）

### 回滚操作

```bash
# 服务级回滚（重启服务）
./scripts/rollback.sh -e prod -t service -s ml-api-service

# 版本级回滚（指定版本）
./scripts/rollback.sh -e prod -t version -v v0.9.5

# 从备份恢复
./scripts/rollback.sh -e prod -t backup -b backup_v0.9.5_20240115.tar.gz

# 蓝绿切换回滚
./scripts/rollback.sh -e prod -t blue-green
```

## 🔍 健康检查

```bash
# 单次健康检查
./scripts/health_check.sh check

# 持续监控（每60秒）
./scripts/health_check.sh watch

# 重启服务
./scripts/health_check.sh restart ml-api-service
```

健康检查内容包括：
- 服务运行状态
- 资源使用情况（CPU/内存）
- API端点可用性
- 数据库连接
- 磁盘空间

## ⚙️ 环境配置

### 环境变量配置

```bash
# 复制模板并修改
cp env/.env.example env/.env.prod

# 编辑配置
vim env/.env.prod
```

关键配置项：
- `ENVIRONMENT` - 环境标识
- `API_PORT` - API服务端口
- `DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASSWORD` - 数据库配置
- `JWT_SECRET_KEY` - JWT密钥（生产环境必须修改）

### 国内镜像源配置

已配置的镜像源：

**Python pip:**
- 清华: https://pypi.tuna.tsinghua.edu.cn/simple
- 阿里云: https://mirrors.aliyun.com/pypi/simple/
- 中科大: https://pypi.mirrors.ustc.edu.cn/simple/
- 豆瓣: http://pypi.douban.com/simple/

**Docker:**
- 中科大: https://docker.mirrors.ustc.edu.cn
- 网易: https://hub-mirror.c.163.com
- 百度: https://mirror.baidubce.com
- Azure: https://dockerhub.azk8s.cn

## 🛠️ 开发流程

### 1. 模型开发

1. 启动Jupyter环境
2. 在Notebook中开发和训练模型
3. 将训练好的模型保存到 `models/` 目录
4. 在API服务中加载模型提供服务

### 2. 模型训练

```bash
# 进入训练环境容器
docker-compose run --rm trainer bash

# 在容器中执行训练脚本
python your_training_script.py
```

### 3. API开发

```bash
# 进入API容器进行开发调试
docker-compose exec api bash

# 修改代码后自动重载（开发环境）
```

## 📊 日志管理

日志目录结构：
```
logs/
├── app.log                 # 应用日志
├── app_dev.log            # 开发环境日志
├── health/                # 健康检查日志
│   └── health_check_YYYYMMDD.log
├── training/              # 模型训练日志
└── rollback/              # 回滚操作日志
```

## 🔒 安全建议（生产环境）

1. **修改默认密码**
   - Jupyter Token/Password
   - 数据库密码
   - API密钥

2. **启用HTTPS**
   - 配置SSL证书
   - 启用Nginx HTTPS配置

3. **访问控制**
   - 配置防火墙规则
   - 启用API密钥认证
   - 限制Jupyter访问IP

4. **资源限制**
   - 配置Docker资源配额
   - 监控CPU/内存使用

5. **定期备份**
   - 模型文件备份
   - 数据库备份
   - 日志归档

## 🐛 故障排查

### 常见问题

1. **服务无法启动**
   ```bash
   # 查看容器日志
   docker-compose logs api
   docker-compose logs jupyter
   ```

2. **API访问失败**
   ```bash
   # 检查服务状态
   docker-compose ps
   
   # 检查端口占用
   netstat -tulpn | grep :8000
   ```

3. **健康检查失败**
   ```bash
   # 手动检查
   curl -v http://localhost:8000/health
   
   # 查看详细日志
   docker-compose logs -f api
   ```

4. **数据库连接问题**
   ```bash
   # 检查数据库容器状态
   docker-compose ps db
   
   # 测试连接
   docker-compose exec db psql -U ml_user -d ml_training
   ```

### 日志分析

```bash
# 实时查看API日志
docker-compose logs -f --tail=100 api

# 搜索错误日志
docker-compose logs api | grep -i error

# 查看Jupyter访问日志
docker-compose logs jupyter | grep -i "302\|200"
```

## 📈 性能优化

1. **使用Gunicorn/Uvicorn多worker**
   ```env
   API_WORKERS=4
   ```

2. **启用缓存**
   - 模型预测结果缓存
   - 静态资源缓存

3. **数据库优化**
   - 连接池配置
   - 索引优化
   - 查询优化

4. **资源监控**
   ```bash
   # 查看容器资源使用
   docker stats
   
   # 持续监控
   ./scripts/health_check.sh watch
   ```

## 📞 支持

如需帮助，请检查：
1. 服务状态 (`docker-compose ps`)
2. 服务日志 (`docker-compose logs`)
3. 健康检查 (`./scripts/health_check.sh check`)
