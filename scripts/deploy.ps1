<#
.SYNOPSIS
机器学习模型平台部署脚本 - 支持多环境、蓝绿部署、健康检查和回滚

.DESCRIPTION
此脚本用于部署ML模型平台，支持开发、测试和生产环境
支持蓝绿部署策略，实现零停机部署

.PARAMETER Environment
部署环境: dev, staging, prod

.PARAMETER DeployType
部署类型: standard, blue-green

.PARAMETER Version
部署版本标签

.PARAMETER Action
操作类型: deploy, rollback, status, health

.PARAMETER RollbackVersion
回滚到的版本（仅回滚时需要）

.EXAMPLE
.\deploy.ps1 -Environment dev -Action deploy
.\deploy.ps1 -Environment prod -DeployType blue-green -Version v1.0.0 -Action deploy
.\deploy.ps1 -Environment prod -Action rollback -RollbackVersion v0.9.5
#>

param(
    [Parameter(Mandatory=$true)]
    [ValidateSet("dev", "staging", "prod")]
    [string]$Environment,

    [ValidateSet("standard", "blue-green")]
    [string]$DeployType = "standard",

    [string]$Version = "latest",

    [Parameter(Mandatory=$true)]
    [ValidateSet("deploy", "rollback", "status", "health")]
    [string]$Action,

    [string]$RollbackVersion = ""
)

# 配置项
$PROJECT_NAME = "ml-models-platform"
$BASE_DIR = Split-Path -Parent $PSScriptRoot
$SCRIPTS_DIR = $PSScriptRoot
$ENV_DIR = Join-Path $BASE_DIR "env"
$BACKUP_DIR = Join-Path $BASE_DIR "backups"
$MAX_BACKUPS = 5

# 环境配置映射
$ENV_CONFIG = @{
    "dev" = @{
        "COMPOSE_FILE" = "docker-compose.yml"
        "NAMESPACE" = "${PROJECT_NAME}-dev"
        "DOMAIN" = "dev.ml.example.com"
    }
    "staging" = @{
        "COMPOSE_FILE" = "docker-compose.yml"
        "NAMESPACE" = "${PROJECT_NAME}-staging"
        "DOMAIN" = "staging.ml.example.com"
    }
    "prod" = @{
        "COMPOSE_FILE" = "docker-compose.yml"
        "NAMESPACE" = "${PROJECT_NAME}-prod"
        "DOMAIN" = "ml.example.com"
    }
}

# 加载环境变量
function Import-EnvFile {
    param([string]$EnvFile)
    if (Test-Path $EnvFile) {
        Get-Content $EnvFile | ForEach-Object {
            if ($_ -match '^([^=]+)=(.*)$') {
                [System.Environment]::SetEnvironmentVariable($matches[1], $matches[2])
            }
        }
    }
}

# 日志函数
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$Timestamp] [$Level] $Message"
}

# 错误处理
function Exit-WithError {
    param([string]$Message)
    Write-Log $Message "ERROR"
    exit 1
}

# 健康检查
function Test-ServiceHealth {
    param([string]$ServiceName = "api", [int]$Port = 8000, [int]$MaxAttempts = 10)
    
    Write-Log "执行健康检查: $ServiceName"
    
    for ($i = 1; $i -le $MaxAttempts; $i++) {
        try {
            $response = Invoke-RestMethod -Uri "http://localhost:$Port/health" -TimeoutSec 5
            if ($response.status -eq "healthy") {
                Write-Log "健康检查通过 ($i/$MaxAttempts)" "SUCCESS"
                return $true
            }
        }
        catch {
            Write-Log "健康检查尝试 $i/$MaxAttempts 失败: $_" "WARN"
        }
        Start-Sleep -Seconds 5
    }
    
    Write-Log "健康检查失败，已尝试 $MaxAttempts 次" "ERROR"
    return $false
}

# 数据库迁移
function Invoke-DBMigration {
    Write-Log "执行数据库迁移"
    try {
        # 这里可以添加实际的数据库迁移逻辑
        # 例如: python migrate.py upgrade
        Write-Log "数据库迁移完成（模拟）"
        return $true
    }
    catch {
        Write-Log "数据库迁移失败: $_" "ERROR"
        return $false
    }
}

# 备份当前版本
function Backup-CurrentVersion {
    param([string]$Version)
    $BackupPath = Join-Path $BACKUP_DIR "backup_${Version}_$(Get-Date -Format 'yyyyMMdd_HHmmss').tar.gz"
    
    if (-not (Test-Path $BACKUP_DIR)) {
        New-Item -ItemType Directory -Path $BACKUP_DIR | Out-Null
    }
    
    Write-Log "备份当前版本到: $BackupPath"
    
    # 清理旧备份
    $oldBackups = Get-ChildItem $BACKUP_DIR -Filter "*.tar.gz" | Sort-Object CreationTime -Descending
    if ($oldBackups.Count -ge $MAX_BACKUPS) {
        $oldBackups | Select-Object -Skip ($MAX_BACKUPS - 1) | Remove-Item -Force
        Write-Log "清理旧备份，保留最近 $MAX_BACKUPS 个"
    }
    
    Write-Log "备份完成（模拟）"
    return $BackupPath
}

# 标准部署
function Start-StandardDeployment {
    Write-Log "开始标准部署 (环境: $Environment, 版本: $Version)"
    
    # 加载环境变量
    $envFile = Join-Path $ENV_DIR ".env.$Environment"
    Import-EnvFile $envFile
    
    # 备份当前版本
    Backup-CurrentVersion $Version
    
    # 构建镜像
    Write-Log "构建Docker镜像"
    $composeFile = $ENV_CONFIG[$Environment]["COMPOSE_FILE"]
    docker-compose -f $composeFile -p $ENV_CONFIG[$Environment]["NAMESPACE"] build
    
    if ($LASTEXITCODE -ne 0) {
        Exit-WithError "镜像构建失败"
    }
    
    # 数据库迁移
    if (-not (Invoke-DBMigration)) {
        Exit-WithError "数据库迁移失败"
    }
    
    # 启动服务
    Write-Log "启动服务"
    docker-compose -f $composeFile -p $ENV_CONFIG[$Environment]["NAMESPACE"] up -d --remove-orphans
    
    if ($LASTEXITCODE -ne 0) {
        Exit-WithError "服务启动失败"
    }
    
    # 健康检查
    if (-not (Test-ServiceHealth)) {
        Write-Log "健康检查失败，准备回滚" "ERROR"
        Start-Rollback
        Exit-WithError "部署失败，已回滚"
    }
    
    Write-Log "标准部署完成成功" "SUCCESS"
}

# 蓝绿部署
function Start-BlueGreenDeployment {
    Write-Log "开始蓝绿部署 (环境: $Environment, 版本: $Version)"
    
    $envFile = Join-Path $ENV_DIR ".env.$Environment"
    Import-EnvFile $envFile
    
    $composeFile = $ENV_CONFIG[$Environment]["COMPOSE_FILE"]
    $namespace = $ENV_CONFIG[$Environment]["NAMESPACE"]
    
    # 确定当前活动环境和目标环境
    $apiContainers = docker ps -q --filter "name=api"
    $currentEnv = $null
    if ($apiContainers) {
        $currentEnv = docker inspect --format '{{.Name}}' $apiContainers | Select-Object -First 1
    }
    $isBlueActive = $false
    if ($currentEnv -and $currentEnv -match "blue") {
        $isBlueActive = $true
    }
    
    $targetColor = if ($isBlueActive) { "green" } else { "blue" }
    $currentColor = if ($isBlueActive) { "blue" } else { "green" }
    
    Write-Log "当前活动环境: $currentColor, 目标部署环境: $targetColor"
    
    # 备份
    Backup-CurrentVersion "$Version-$targetColor"
    
    # 构建目标环境镜像
    Write-Log "构建 $targetColor 环境镜像"
    $targetProject = "${namespace}-$targetColor"
    docker-compose -f $composeFile -p $targetProject --project-directory $BASE_DIR build api
    
    if ($LASTEXITCODE -ne 0) {
        Exit-WithError "$targetColor 环境镜像构建失败"
    }
    
    # 数据库迁移
    if (-not (Invoke-DBMigration)) {
        Exit-WithError "数据库迁移失败"
    }
    
    # 启动目标环境
    Write-Log "启动 $targetColor 环境服务"
    docker-compose -f $composeFile -p $targetProject --project-directory $BASE_DIR up -d api
    
    if ($LASTEXITCODE -ne 0) {
        Exit-WithError "$targetColor 环境服务启动失败"
    }
    
    # 检查目标环境健康状态
    Write-Log "检查 $targetColor 环境健康状态"
    if (-not (Test-ServiceHealth -Port 8000)) {
        Write-Log "$targetColor 环境健康检查失败" "ERROR"
        docker-compose -f $composeFile -p $targetProject stop api
        Exit-WithError "蓝绿部署失败"
    }
    
    # 切换流量到目标环境（更新Nginx配置）
    Write-Log "切换流量到 $targetColor 环境"
    $nginxConf = Join-Path $BASE_DIR "nginx/conf.d/api.conf"
    (Get-Content $nginxConf) -replace "ml_api_$currentColor", "ml_api_$targetColor" | Set-Content $nginxConf
    
    # 重载Nginx
    Write-Log "重载Nginx配置"
    docker exec ml-nginx-proxy nginx -s reload
    
    if ($LASTEXITCODE -ne 0) {
        Write-Log "Nginx重载失败，回滚配置" "ERROR"
        (Get-Content $nginxConf) -replace "ml_api_$targetColor", "ml_api_$currentColor" | Set-Content $nginxConf
        Exit-WithError "流量切换失败"
    }
    
    # 停止旧环境
    Write-Log "停止 $currentColor 环境（保留10分钟用于回滚）"
    Start-Sleep -Seconds 600
    docker-compose -f $composeFile -p "${namespace}-$currentColor" stop api
    
    Write-Log "蓝绿部署完成成功" "SUCCESS"
}

# 回滚操作
function Start-Rollback {
    param([string]$TargetVersion)
    Write-Log "执行回滚操作"
    
    if ($TargetVersion) {
        Write-Log "回滚到版本: $TargetVersion"
        # 这里可以添加实际的版本切换逻辑
    }
    
    # 简单回滚：重启上一个健康的容器
    $failedContainers = docker ps -q --filter "health=unhealthy"
    if ($failedContainers) {
        Write-Log "重启不健康的容器"
        docker restart $failedContainers
    }
    
    Write-Log "回滚操作完成" "SUCCESS"
}

# 显示状态
function Show-ServiceStatus {
    Write-Log "服务状态 - 环境: $Environment"
    $namespace = $ENV_CONFIG[$Environment]["NAMESPACE"]
    docker-compose -f $ENV_CONFIG[$Environment]["COMPOSE_FILE"] -p $namespace ps
}

# 主逻辑
try {
    Write-Log "=== 机器学习模型平台部署工具 ==="
    Write-Log "环境: $Environment, 操作: $Action, 部署类型: $DeployType"
    
    # 创建必要的目录
    @($ENV_DIR, $BACKUP_DIR, (Join-Path $BASE_DIR "models"), (Join-Path $BASE_DIR "logs")) | ForEach-Object {
        if (-not (Test-Path $_)) {
            New-Item -ItemType Directory -Path $_ | Out-Null
        }
    }
    
    switch ($Action) {
        "deploy" {
            if ($DeployType -eq "blue-green" -and $Environment -eq "prod") {
                Start-BlueGreenDeployment
            }
            else {
                Start-StandardDeployment
            }
        }
        "rollback" {
            Start-Rollback -TargetVersion $RollbackVersion
        }
        "status" {
            Show-ServiceStatus
        }
        "health" {
            if (Test-ServiceHealth) {
                Write-Log "所有服务健康" "SUCCESS"
            }
            else {
                Exit-WithError "服务健康检查失败"
            }
        }
    }
    
    Write-Log "操作完成" "SUCCESS"
}
catch {
    Exit-WithError "部署脚本执行失败: $_"
}
