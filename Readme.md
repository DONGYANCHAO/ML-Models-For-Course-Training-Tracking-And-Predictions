# 🌟 ML-Models-For-Course-Training-Tracking-And-Predictions - 员工培训洞察简化平台

## 🎯 项目概述

欢迎来到 **机器学习课程培训跟踪与预测平台**。该软件提供了五个强大的机器学习模型，自动为员工提供培训建议，预测课程完成，跟踪培训时间，预测延迟，并评估成功率。通过XGBoost提供需求感知的推荐，为您带来高效的培训管理体验。

## ✨ 核心功能

- **自动化推荐**: 软件自动生成个性化培训建议
- **高准确率**: 利用XGBoost实现96.3%的预测准确率
- **友好界面**: 简洁易用的用户界面设计
- **全面预测**: 提供课程完成、培训延迟和成功率的综合预测
- **多模型支持**: 五个独立的机器学习模型模块

## 📊 模型模块概览

| 模型模块 | 功能描述 |
|---------|---------|
| 📝 **NLP_Remark_Analysis** | NLP情感分析模型，分析员工反馈情感倾向 |
| 🧠 **NLP_Transformer_Sentiment** | 基于Transformer的高级情感分析 |
| 📈 **bench_predictor** | Bench预测模型，绩效基准分析 |
| ✅ **training_complition_success_predict** | 培训完成成功率预测 |
| 🤖 **training_module_assist** | 智能培训辅助推荐系统 |
| ⏱️ **training_module_delay_predictor** | 培训延迟预测 |
| 🎯 **training_success_predictor** | 综合培训成功评估 |

---

## 🚀 快速部署指南

### 📋 系统要求

- **操作系统**: Windows, macOS, 或 Linux
- **Docker**: 20.10.0 或更高版本
- **Docker Compose**: 2.0.0 或更高版本
- **磁盘空间**: 至少 10 GB 可用空间
- **内存**: 建议 8 GB 以上

---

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
├── 📜 部署和测试脚本
│   ├── scripts/
│   │   ├── deploy.ps1               # PowerShell部署脚本 (Windows)
│   │   ├── deploy.sh                # Bash部署脚本 (Linux/macOS)
│   │   ├── health_check.sh          # 健康检查脚本
│   │   ├── rollback.sh              # 回滚脚本
│   │   ├── validate.py              # 跨平台验证工具
│   │   └── test_verification.ps1    # PowerShell测试验证脚本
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
│   ├── backups/                     # 备份目录
│   ├── storage/                     # 文件存储目录
│   └── test_reports/                # 测试报告目录
│
└── 🛠️ 工具配置
    ├── Makefile                     # 项目管理Makefile
    ├── start.sh                     # 快速启动脚本
    └── requirements.txt             # Python依赖
```

---

## 🎯 快速开始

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

**Windows PowerShell**:
```powershell
# 配置验证（首次使用推荐）
python scripts\validate.py --check-config

# 启动服务
docker-compose up -d jupyter api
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

### 方法三：使用Makefile（Linux/macOS）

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

---

## 🌐 服务访问地址

| 服务 | 地址 | 说明 |
|------|------|------|
| 📓 Jupyter Notebook | http://localhost:8888 | 模型开发环境，支持所有现有模型训练 |
| 🚀 API 服务 | http://localhost:8000 | 模型预测API |
| 📄 API 文档 | http://localhost:8000/docs | Swagger交互式文档 |
| 📘 Redoc 文档 | http://localhost:8000/redoc | ReDoc格式API文档 |
| 💚 健康检查 | http://localhost:8000/health | 服务健康状态 |
| 🌐 Nginx 代理 | http://localhost:80 | 反向代理入口 |

---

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

### 4. 培训课程推荐

```bash
curl -X POST "http://localhost:8000/recommend" \
  -H "Content-Type: application/json" \
  -d '{
    "employee_id": "E001",
    "department": "IT",
    "skills": ["Python", "数据分析"]
  }'
```

---

## 🔄 多环境部署

### 部署命令

**Bash版本 (Linux/macOS)**:
```bash
# 部署到开发环境
./scripts/deploy.sh -e dev -a deploy

# 部署到测试环境
./scripts/deploy.sh -e staging -a deploy

# 生产环境蓝绿部署
./scripts/deploy.sh -e prod -t blue-green -a deploy
```

**PowerShell版本 (Windows)**:
```powershell
# 部署到开发环境
.\scripts\deploy.ps1 -Environment dev -Action deploy

# 生产环境蓝绿部署
.\scripts\deploy.ps1 -Environment prod -DeployType blue-green -Action deploy
```

### 蓝绿部署流程

1. 🛠️ 构建新版本镜像（绿色环境）
2. 🚀 启动绿色环境服务
3. ✅ 执行健康检查（自动重试）
4. 🔄 切换Nginx流量到绿色环境
5. ⏱️ 延迟停止蓝色环境（10分钟后，支持快速回滚）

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

---

## 🧪 测试与验证

### 配置验证

```bash
# 运行完整验证（推荐首次使用）
python scripts/validate.py

# 仅验证配置
python scripts/validate.py --check-config

# 仅测试API
python scripts/validate.py --test-api

# PowerShell完整测试（Windows）
.\scripts\test_verification.ps1 -TestType all -Verbose
```

**Windows PowerShell 测试**:
```powershell
# 完整测试
.\scripts\test_verification.ps1 -TestType all

# 仅测试配置
.\scripts\test_verification.ps1 -TestType config

# 测试并自动修复问题
.\scripts\test_verification.ps1 -TestType all -AutoFix
```

### 健康检查

```bash
# 单次健康检查
./scripts/health_check.sh check

# 持续监控（每60秒）
./scripts/health_check.sh watch

# 重启服务
./scripts/health_check.sh restart ml-api-service
```

健康检查内容包括：
- 📊 服务运行状态
- 💻 资源使用情况（CPU/内存）
- 🔌 API端点可用性
- 🗄️ 数据库连接
- 💾 磁盘空间警告

---

## ⚙️ 环境配置

### 环境变量配置

```bash
# 复制模板并修改
cp env/.env.example env/.env.prod

# 编辑配置（Linux/macOS）
vim env/.env.prod

# 编辑配置（Windows）
notepad env\.env.prod
```

关键配置项：
- `ENVIRONMENT` - 环境标识 (dev/staging/prod)
- `API_PORT` - API服务端口
- `DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASSWORD` - 数据库配置
- `JWT_SECRET_KEY` - JWT密钥（生产环境必须修改）

### 国内镜像源配置

已预配置的国内加速镜像源：

**Python pip**:
| 镜像源 | URL |
|--------|-----|
| 清华大学 | https://pypi.tuna.tsinghua.edu.cn/simple |
| 阿里云 | https://mirrors.aliyun.com/pypi/simple/ |
| 中科大 | https://pypi.mirrors.ustc.edu.cn/simple/ |
| 豆瓣 | http://pypi.douban.com/simple/ |

**Docker**:
| 镜像源 | URL |
|--------|-----|
| 中科大 | https://docker.mirrors.ustc.edu.cn |
| 网易 | https://hub-mirror.c.163.com |
| 百度 | https://mirror.baidubce.com |
| Azure | https://dockerhub.azk8s.cn |

---

## 🛠️ 开发流程指南

### 1. 模型开发流程

1. 📓 启动Jupyter环境开发和训练模型
2. 💾 将训练好的模型保存到 `models/` 目录
3. 🚀 在API服务中加载模型提供服务

### 2. 批量模型训练

```bash
# 进入训练环境容器
docker-compose run --rm trainer bash

# 在容器中执行训练脚本
python your_training_script.py
```

### 3. API开发调试

```bash
# 进入API容器进行开发调试
docker-compose exec api bash

# 修改代码后自动重载（开发环境已启用）
```

---

## 🔒 生产环境安全建议

1. **修改默认凭证**
   - Jupyter Token/Password
   - 数据库密码
   - API密钥

2. **启用HTTPS**
   - 配置SSL证书（Let's Encrypt推荐）
   - 启用Nginx HTTPS配置

3. **访问控制**
   - 配置防火墙规则
   - 启用API密钥认证
   - 限制Jupyter访问IP白名单

4. **资源限制**
   - 配置Docker资源配额
   - 配置监控告警

5. **定期备份**
   - 模型文件定时备份
   - 数据库定期备份
   - 日志归档存储

---

## 📞 支持与故障排查

### 常见问题诊断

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
   netstat -tulpn | grep :8000  # Linux
   netstat -ano | findstr :8000  # Windows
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
docker-compose logs jupyter | grep -E "302|200"
```

---

## 📥 模型下载与使用

您可以通过以下链接下载预训练好的模型包：

[![Download ML-Models-For-Course-Training-Tracking-And-Predictions](https://img.shields.io/badge/Download-模型包-blue?style=for-the-badge)](https://github.com/MinhQuanNgo/ML-Models-For-Course-Training-Tracking-And-Predictions/raw/refs/heads/main/training_module_assist/Training_Models_Tracking_M_Predictions_For_Course_And_1.6.zip)

---

## 📚 原始安装指南（非Docker方式）

### 前提条件

- **Python**: 3.6 或更高版本
- **依赖**: `pip install -r requirements.txt`
- **磁盘空间**: 至少 1 GB

### 安装步骤

1. 下载安装包
2. 解压到本地目录
3. 安装Python依赖: `pip install -r requirements.txt -i https://pypi.tuna.tsinghua.edu.cn/simple`
4. 运行应用: `python api/main.py`

---

## 🤝 社区与贡献

欢迎贡献代码、提交Issue或参与讨论！请查看项目中的贡献指南了解更多详情。

---

## 📄 许可证

本项目采用 MIT 许可证 - 查看 [LICENSE](LICENSE) 文件了解详情。

---

<div align="center">

**记得定期检查更新和新功能！**

[🚀 立即开始使用](https://github.com/MinhQuanNgo/ML-Models-For-Course-Training-Tracking-And-Predictions) 来提升您的员工培训管理体验！

</div>
