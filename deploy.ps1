<#
.SYNOPSIS
    ML课程培训跟踪与预测项目 - PowerShell自动化部署脚本
.DESCRIPTION
    支持多环境部署、健康检查、回滚机制、蓝绿部署
.PARAMETER Environment
    部署环境 (dev|staging|prod)
.PARAMETER Action
    操作类型 (deploy|rollback|status|logs|stop|restart|health-check|backup|clean)
.PARAMETER Tag
    镜像标签
.PARAMETER BlueGreen
    启用蓝绿部署
.PARAMETER SkipHealthCheck
    跳过健康检查
.PARAMETER SkipDbMigration
    跳过数据库迁移
.EXAMPLE
    .\deploy.ps1 -Environment prod -Action deploy
    .\deploy.ps1 -Environment staging -Tag v1.2.0 -Action deploy
    .\deploy.ps1 -Environment prod -BlueGreen -Action deploy
#>

[CmdletBinding()]
param(
    [Parameter()]
    [ValidateSet('dev', 'staging', 'prod')]
    [string]$Environment = 'dev',
    
    [Parameter()]
    [ValidateSet('deploy', 'rollback', 'status', 'logs', 'stop', 'restart', 'health-check', 'backup', 'clean')]
    [string]$Action = 'deploy',
    
    [Parameter()]
    [string]$Tag = 'latest',
    
    [Parameter()]
    [switch]$BlueGreen,
    
    [Parameter()]
    [switch]$SkipHealthCheck,
    
    [Parameter()]
    [switch]$SkipDbMigration
)

# ============================================
# 配置
# ============================================
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectName = "ml-training"
$BackupDir = Join-Path $ScriptDir "backups"
$LogDir = Join-Path $ScriptDir "logs"

# ============================================
# 日志函数
# ============================================
function Write-Log {
    param(
        [string]$Message,
        [ValidateSet('Info', 'Success', 'Warn', 'Error')]
        [string]$Level = 'Info'
    )
    
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $colors = @{
        'Info' = 'Cyan'
        'Success' = 'Green'
        'Warn' = 'Yellow'
        'Error' = 'Red'
    }
    
    Write-Host "[$($Level.ToUpper())] $timestamp - $Message" -ForegroundColor $colors[$Level]
}

# ============================================
# 环境验证
# ============================================
function Test-Environment {
    Write-Log "验证环境配置..." -Level 'Info'
    
    # 检查Docker
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        Write-Log "Docker未安装" -Level 'Error'
        exit 1
    }
    
    # 检查Docker Compose
    if (-not (Get-Command docker-compose -ErrorAction SilentlyContinue)) {
        Write-Log "Docker Compose未安装" -Level 'Error'
        exit 1
    }
    
    # 检查环境变量文件
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $defaultEnvFile = Join-Path $ScriptDir ".env"
    $exampleEnvFile = Join-Path $ScriptDir ".env.example"
    
    if (-not (Test-Path $envFile)) {
        if (Test-Path $defaultEnvFile) {
            Write-Log "使用默认.env文件" -Level 'Warn'
            Copy-Item $defaultEnvFile $envFile
        } elseif (Test-Path $exampleEnvFile) {
            Write-Log "创建默认环境配置文件" -Level 'Warn'
            Copy-Item $exampleEnvFile $envFile
        }
    }
    
    Write-Log "环境验证通过" -Level 'Success'
}

# ============================================
# 创建必要目录
# ============================================
function Initialize-Directories {
    Write-Log "创建必要目录..." -Level 'Info'
    
    @($BackupDir, $LogDir, (Join-Path $ScriptDir 'models'), (Join-Path $ScriptDir 'api')) | ForEach-Object {
        if (-not (Test-Path $_)) {
            New-Item -ItemType Directory -Path $_ -Force | Out-Null
        }
    }
    
    Write-Log "目录创建完成" -Level 'Success'
}

# ============================================
# 备份当前版本
# ============================================
function Backup-CurrentVersion {
    Write-Log "备份当前版本..." -Level 'Info'
    
    $backupName = "${ProjectName}_${Environment}_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
    $backupPath = Join-Path $BackupDir $backupName
    
    New-Item -ItemType Directory -Path $backupPath -Force | Out-Null
    
    # 备份docker-compose配置
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    if (Test-Path $composeFile) {
        Copy-Item $composeFile $backupPath
    }
    
    # 备份环境变量
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    if (Test-Path $envFile) {
        Copy-Item $envFile $backupPath
    }
    
    # 记录当前版本
    $versionFile = Join-Path $ScriptDir ".current_version_$Environment"
    $backupFile = Join-Path $ScriptDir ".last_backup_$Environment"
    
    $Tag | Out-File $versionFile -Force
    $backupName | Out-File $backupFile -Force
    
    Write-Log "备份完成: $backupPath" -Level 'Success'
    return $backupPath
}

# ============================================
# 数据库迁移
# ============================================
function Invoke-DatabaseMigration {
    if ($SkipDbMigration) {
        Write-Log "跳过数据库迁移" -Level 'Warn'
        return
    }
    
    Write-Log "执行数据库迁移..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    # 等待数据库就绪
    $retries = 30
    $waitTime = 2
    
    while ($retries -gt 0) {
        try {
            $result = docker-compose -f $composeFile --env-file $envFile exec -T postgres pg_isready -U mluser 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Log "数据库已就绪" -Level 'Success'
                break
            }
        } catch {
            # 继续等待
        }
        
        Write-Log "等待数据库就绪... ($retries 次重试剩余)" -Level 'Info'
        Start-Sleep -Seconds $waitTime
        $retries--
    }
    
    if ($retries -eq 0) {
        Write-Log "数据库连接超时" -Level 'Error'
        return
    }
    
    # 执行迁移脚本
    $migrationsDir = Join-Path $ScriptDir "migrations"
    if (Test-Path $migrationsDir) {
        Get-ChildItem -Path $migrationsDir -Filter "*.sql" | ForEach-Object {
            Write-Log "执行迁移: $($_.Name)" -Level 'Info'
            $content = Get-Content $_.FullName -Raw
            docker-compose -f $composeFile --env-file $envFile exec -T postgres psql -U mluser -d ml_training -c $content
        }
    }
    
    Write-Log "数据库迁移完成" -Level 'Success'
}

# ============================================
# 健康检查
# ============================================
function Test-Health {
    if ($SkipHealthCheck) {
        Write-Log "跳过健康检查" -Level 'Warn'
        return $true
    }
    
    Write-Log "执行健康检查..." -Level 'Info'
    
    $services = @('api', 'jupyter', 'postgres', 'redis')
    $failed = 0
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    foreach ($service in $services) {
        Write-Log "检查服务: $service" -Level 'Info'
        
        try {
            $containerId = docker-compose -f $composeFile --env-file $envFile ps -q $service 2>&1
            if (-not $containerId) {
                Write-Log "服务未运行: $service" -Level 'Error'
                $failed++
                continue
            }
            
            $healthStatus = docker inspect --format='{{.State.Health.Status}}' $containerId 2>&1
            if ($healthStatus -eq 'healthy' -or $healthStatus -eq 'none') {
                Write-Log "服务健康: $service" -Level 'Success'
            } else {
                Write-Log "服务不健康: $service (状态: $healthStatus)" -Level 'Error'
                $failed++
            }
        } catch {
            Write-Log "检查服务失败: $service - $_" -Level 'Error'
            $failed++
        }
    }
    
    if ($failed -gt 0) {
        Write-Log "健康检查失败: $failed 个服务异常" -Level 'Error'
        return $false
    }
    
    Write-Log "所有健康检查通过" -Level 'Success'
    return $true
}

# ============================================
# 标准部署
# ============================================
function Start-StandardDeploy {
    Write-Log "开始标准部署到 $Environment 环境..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    # 拉取最新镜像
    Write-Log "拉取最新镜像..." -Level 'Info'
    docker-compose -f $composeFile --env-file $envFile pull
    
    # 构建镜像
    Write-Log "构建镜像..." -Level 'Info'
    docker-compose -f $composeFile --env-file $envFile build --no-cache
    
    # 停止旧服务
    Write-Log "停止旧服务..." -Level 'Info'
    docker-compose -f $composeFile --env-file $envFile down --remove-orphans
    
    # 启动新服务
    Write-Log "启动新服务..." -Level 'Info'
    docker-compose -f $composeFile --env-file $envFile up -d
    
    # 等待服务启动
    Write-Log "等待服务启动..." -Level 'Info'
    Start-Sleep -Seconds 20
    
    # 数据库迁移
    Invoke-DatabaseMigration
    
    # 健康检查
    if (-not (Test-Health)) {
        Write-Log "健康检查失败，执行回滚..." -Level 'Error'
        Start-Rollback
        exit 1
    }
    
    Write-Log "部署完成" -Level 'Success'
}

# ============================================
# 蓝绿部署
# ============================================
function Start-BlueGreenDeploy {
    Write-Log "开始蓝绿部署..." -Level 'Info'
    
    $colorFile = Join-Path $ScriptDir ".deployment_color_$Environment"
    $currentColor = if (Test-Path $colorFile) { Get-Content $colorFile } else { 'blue' }
    $newColor = if ($currentColor -eq 'blue') { 'green' } else { 'blue' }
    
    Write-Log "当前环境: $currentColor, 部署到: $newColor" -Level 'Info'
    
    $env:DEPLOYMENT_COLOR = $newColor
    $env:COMPOSE_PROJECT_NAME = "${ProjectName}_${newColor}"
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    # 部署到新环境
    docker-compose -f $composeFile --env-file $envFile pull
    docker-compose -f $composeFile --env-file $envFile up -d
    
    # 等待服务就绪
    Write-Log "等待新环境就绪..." -Level 'Info'
    Start-Sleep -Seconds 30
    
    # 健康检查
    if (Test-Health) {
        Write-Log "新环境健康检查通过" -Level 'Success'
        
        # 切换流量
        $newColor | Out-File $colorFile -Force
        
        # 停止旧环境
        $env:COMPOSE_PROJECT_NAME = "${ProjectName}_${currentColor}"
        docker-compose -f $composeFile --env-file $envFile down
        
        Write-Log "蓝绿部署完成，当前环境: $newColor" -Level 'Success'
    } else {
        Write-Log "新环境健康检查失败，回滚..." -Level 'Error'
        
        # 停止新环境
        $env:COMPOSE_PROJECT_NAME = "${ProjectName}_${newColor}"
        docker-compose -f $composeFile --env-file $envFile down
        
        exit 1
    }
}

# ============================================
# 回滚
# ============================================
function Start-Rollback {
    Write-Log "开始回滚..." -Level 'Info'
    
    $backupFile = Join-Path $ScriptDir ".last_backup_$Environment"
    if (-not (Test-Path $backupFile)) {
        Write-Log "没有找到备份记录" -Level 'Error'
        exit 1
    }
    
    $lastBackup = Get-Content $backupFile
    $backupPath = Join-Path $BackupDir $lastBackup
    
    if (-not (Test-Path $backupPath)) {
        Write-Log "备份目录不存在: $backupPath" -Level 'Error'
        exit 1
    }
    
    Write-Log "回滚到备份: $lastBackup" -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    # 停止当前服务
    docker-compose -f $composeFile --env-file $envFile down
    
    # 恢复配置
    $backupCompose = Join-Path $backupPath "docker-compose.yml"
    if (Test-Path $backupCompose) {
        Copy-Item $backupCompose $ScriptDir
    }
    
    $backupEnv = Join-Path $backupPath ".env.$Environment"
    if (Test-Path $backupEnv) {
        Copy-Item $backupEnv $ScriptDir
    }
    
    # 重新启动服务
    docker-compose -f $composeFile --env-file $envFile up -d
    
    Write-Log "回滚完成" -Level 'Success'
}

# ============================================
# 查看状态
# ============================================
function Show-Status {
    Write-Log "查看服务状态..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    Write-Host "`n=== 容器状态 ===" -ForegroundColor Cyan
    docker-compose -f $composeFile --env-file $envFile ps
    
    Write-Host "`n=== 资源使用 ===" -ForegroundColor Cyan
    docker stats --no-stream --format "table {{.Name}}`t{{.CPUPerc}}`t{{.MemUsage}}`t{{.NetIO}}`t{{.BlockIO}}"
}

# ============================================
# 查看日志
# ============================================
function Show-Logs {
    Write-Log "查看日志..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    docker-compose -f $composeFile --env-file $envFile logs -f --tail=100
}

# ============================================
# 停止服务
# ============================================
function Stop-Services {
    Write-Log "停止服务..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    docker-compose -f $composeFile --env-file $envFile down
    Write-Log "服务已停止" -Level 'Success'
}

# ============================================
# 重启服务
# ============================================
function Restart-Services {
    Write-Log "重启服务..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    docker-compose -f $composeFile --env-file $envFile restart
    Start-Sleep -Seconds 10
    Test-Health | Out-Null
    Write-Log "服务已重启" -Level 'Success'
}

# ============================================
# 清理资源
# ============================================
function Clear-Resources {
    Write-Log "清理资源..." -Level 'Info'
    
    $envFile = Join-Path $ScriptDir ".env.$Environment"
    $composeFile = Join-Path $ScriptDir "docker-compose.yml"
    
    # 停止服务
    docker-compose -f $composeFile --env-file $envFile down -v
    
    # 清理未使用的镜像
    docker image prune -af --filter "label=project=$ProjectName"
    
    # 清理未使用的卷
    docker volume prune -f
    
    Write-Log "清理完成" -Level 'Success'
}

# ============================================
# 主函数
# ============================================
function Main {
    Write-Log "============================================" -Level 'Info'
    Write-Log "ML课程培训跟踪与预测项目 - 部署脚本" -Level 'Info'
    Write-Log "环境: $Environment" -Level 'Info'
    Write-Log "操作: $Action" -Level 'Info'
    Write-Log "标签: $Tag" -Level 'Info'
    Write-Log "蓝绿部署: $BlueGreen" -Level 'Info'
    Write-Log "============================================" -Level 'Info'
    
    Test-Environment
    Initialize-Directories
    
    switch ($Action) {
        'deploy' {
            Backup-CurrentVersion | Out-Null
            if ($BlueGreen) {
                Start-BlueGreenDeploy
            } else {
                Start-StandardDeploy
            }
        }
        'rollback' { Start-Rollback }
        'status' { Show-Status }
        'logs' { Show-Logs }
        'stop' { Stop-Services }
        'restart' { Restart-Services }
        'health-check' { Test-Health | Out-Null }
        'backup' { Backup-CurrentVersion | Out-Null }
        'clean' { Clear-Resources }
        default {
            Write-Log "未知操作: $Action" -Level 'Error'
            exit 1
        }
    }
}

# 执行主函数
Main
