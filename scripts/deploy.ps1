param(
    [Parameter(Mandatory=$true, Position=0)]
    [ValidateSet("deploy", "rollback", "status", "logs", "health", "stop", "start", "clean", "blue-green")]
    [string]$Command,
    
    [Parameter(Mandatory=$true, Position=1)]
    [ValidateSet("dev", "staging", "prod")]
    [string]$Environment,
    
    [string]$Version = "latest",
    [switch]$NoCache,
    [switch]$SkipMigration,
    [string]$Service
)

$ErrorActionPreference = "Stop"
$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
$PROJECT_ROOT = Split-Path -Parent $SCRIPT_DIR
$DOCKER_DIR = Join-Path $PROJECT_ROOT "docker"

function Write-LogInfo {
    param([string]$Message)
    Write-Host "[INFO] " -ForegroundColor Blue -NoNewline
    Write-Host $Message
}

function Write-LogSuccess {
    param([string]$Message)
    Write-Host "[SUCCESS] " -ForegroundColor Green -NoNewline
    Write-Host $Message
}

function Write-LogWarning {
    param([string]$Message)
    Write-Host "[WARNING] " -ForegroundColor Yellow -NoNewline
    Write-Host $Message
}

function Write-LogError {
    param([string]$Message)
    Write-Host "[ERROR] " -ForegroundColor Red -NoNewline
    Write-Host $Message
}

function Test-Prerequisites {
    Write-LogInfo "Checking prerequisites..."
    
    $docker = Get-Command docker -ErrorAction SilentlyContinue
    $dockerCompose = Get-Command docker-compose -ErrorAction SilentlyContinue
    
    if (-not $docker) {
        Write-LogError "Docker is not installed. Please install Docker Desktop first."
        exit 1
    }
    
    if (-not $dockerCompose) {
        Write-LogError "Docker Compose is not installed. Please install Docker Compose first."
        exit 1
    }
    
    Write-LogSuccess "Prerequisites check passed"
}

function Get-EnvFile {
    param([string]$Env)
    return Join-Path $DOCKER_DIR ".env.$Env"
}

function Import-EnvFile {
    param([string]$Env)
    
    $envFile = Get-EnvFile -Env $Env
    
    if (Test-Path $envFile) {
        Write-LogInfo "Loading environment variables from $envFile"
        Get-Content $envFile | Where-Object { $_ -notmatch "^#" -and $_ -match "=" } | ForEach-Object {
            $parts = $_.Split("=", 2)
            $name = $parts[0].Trim()
            $value = $parts[1].Trim()
            [Environment]::SetEnvironmentVariable($name, $value, "Process")
        }
    } else {
        Write-LogWarning "Environment file $envFile not found, using defaults"
    }
}

function Get-ComposeFile {
    param([string]$Env)
    return Join-Path $DOCKER_DIR "docker-compose.$Env.yml"
}

function Invoke-DatabaseMigration {
    param([string]$Env)
    
    Write-LogInfo "Running database migration for $Env environment..."
    
    $composeFile = Get-ComposeFile -Env $Env
    
    if ($Env -eq "prod" -or $Env -eq "staging") {
        docker-compose -f $composeFile run --rm training-service python migrations/migrate.py
    } else {
        Write-LogInfo "Skipping migration for development environment"
    }
    
    Write-LogSuccess "Database migration completed"
}

function Invoke-HealthCheck {
    param(
        [string]$Env,
        [int]$Timeout = 60,
        [int]$Interval = 5
    )
    
    Write-LogInfo "Running health checks..."
    
    $composeFile = Get-ComposeFile -Env $Env
    $startTime = Get-Date
    $healthy = $false
    
    while (((Get-Date) - $startTime).TotalSeconds -lt $Timeout) {
        try {
            $apiHealth = docker-compose -f $composeFile exec -T api-service curl -sf http://localhost:8000/health 2>$null
            $redisHealth = docker-compose -f $composeFile exec -T redis redis-cli ping 2>$null
            
            if ($apiHealth -and $redisHealth -match "PONG") {
                $healthy = $true
                break
            }
        } catch {
        }
        
        Start-Sleep -Seconds $Interval
    }
    
    if ($healthy) {
        Write-LogSuccess "All health checks passed"
        return $true
    } else {
        Write-LogError "Health checks failed"
        return $false
    }
}

function Invoke-Deploy {
    param(
        [string]$Env,
        [string]$Ver,
        [bool]$Cache = $true,
        [bool]$Migration = $true
    )
    
    Write-LogInfo "Starting deployment to $Env environment (version: $Ver)"
    
    Import-EnvFile -Env $Env
    Test-Prerequisites
    
    [Environment]::SetEnvironmentVariable("VERSION", $Ver, "Process")
    
    $composeFile = Get-ComposeFile -Env $Env
    
    if (-not (Test-Path $composeFile)) {
        Write-LogError "Compose file not found: $composeFile"
        exit 1
    }
    
    Write-LogInfo "Pulling latest images..."
    docker-compose -f $composeFile pull
    
    if ($Migration) {
        Invoke-DatabaseMigration -Env $Env
    }
    
    Write-LogInfo "Building images..."
    $buildArgs = @("-f", $composeFile, "build")
    if (-not $Cache) {
        $buildArgs += "--no-cache"
    }
    & docker-compose @buildArgs
    
    Write-LogInfo "Starting services..."
    docker-compose -f $composeFile up -d --remove-orphans
    
    Write-LogInfo "Waiting for services to be healthy..."
    Start-Sleep -Seconds 10
    
    if (Invoke-HealthCheck -Env $Env) {
        Write-LogSuccess "Deployment completed successfully!"
    } else {
        Write-LogError "Health check failed. Rolling back..."
        Invoke-Rollback -Env $Env
        exit 1
    }
}

function Invoke-BlueGreenDeploy {
    param(
        [string]$Env,
        [string]$Ver
    )
    
    Write-LogInfo "Starting blue-green deployment for $Env environment..."
    
    $composeFile = Get-ComposeFile -Env $Env
    $currentColor = Get-CurrentColor -Env $Env
    $newColor = if ($currentColor -eq "blue") { "green" } else { "blue" }
    
    Write-LogInfo "Current deployment: $currentColor, deploying to: $newColor"
    
    [Environment]::SetEnvironmentVariable("DEPLOYMENT_COLOR", $newColor, "Process")
    [Environment]::SetEnvironmentVariable("VERSION", $Ver, "Process")
    
    $projectName = "ml-$Env-$newColor"
    
    Write-LogInfo "Building and starting $newColor deployment..."
    docker-compose -f $composeFile -p $projectName up -d --build
    
    Write-LogInfo "Waiting for $newColor deployment to be healthy..."
    Start-Sleep -Seconds 15
    
    if (Invoke-HealthCheck -Env $Env) {
        Write-LogInfo "Switching traffic to $newColor deployment..."
        Switch-Traffic -Env $Env -Color $newColor
        
        Write-LogInfo "Stopping old $currentColor deployment..."
        $oldProject = "ml-$Env-$currentColor"
        docker-compose -f $composeFile -p $oldProject down
        
        Write-LogSuccess "Blue-green deployment completed successfully!"
    } else {
        Write-LogError "Health check failed for $newColor deployment. Aborting..."
        docker-compose -f $composeFile -p $projectName down
        exit 1
    }
}

function Get-CurrentColor {
    param([string]$Env)
    
    $blueContainers = docker ps --filter "name=ml-$Env-blue" --format "{{.Names}}" 2>$null
    
    if ($blueContainers) {
        return "blue"
    }
    return "green"
}

function Switch-Traffic {
    param(
        [string]$Env,
        [string]$Color
    )
    
    Write-LogInfo "Updating load balancer configuration for $Color deployment..."
    
    $containerName = "ml-nginx-$Env"
    
    try {
        docker exec $containerName nginx -s reload 2>$null
    } catch {
        Write-LogWarning "Could not reload nginx configuration"
    }
}

function Invoke-Rollback {
    param(
        [string]$Env,
        [string]$Ver = "previous"
    )
    
    Write-LogWarning "Starting rollback for $Env environment..."
    
    Import-EnvFile -Env $Env
    
    $composeFile = Get-ComposeFile -Env $Env
    
    Write-LogInfo "Getting previous version..."
    $images = docker images --format "{{.Tag}}" "ml-api" 2>$null
    $previousVersion = ($images | Where-Object { $_ -ne "latest" } | Select-Object -First 1)
    
    if (-not $previousVersion) {
        Write-LogError "No previous version found for rollback"
        exit 1
    }
    
    Write-LogInfo "Rolling back to version: $previousVersion"
    [Environment]::SetEnvironmentVariable("VERSION", $previousVersion, "Process")
    
    Write-LogInfo "Stopping current services..."
    docker-compose -f $composeFile down
    
    Write-LogInfo "Starting services with previous version..."
    docker-compose -f $composeFile up -d
    
    Write-LogInfo "Waiting for services to be healthy..."
    Start-Sleep -Seconds 10
    
    if (Invoke-HealthCheck -Env $Env) {
        Write-LogSuccess "Rollback completed successfully!"
    } else {
        Write-LogError "Rollback health check failed. Manual intervention required."
        exit 1
    }
}

function Get-DeploymentStatus {
    param([string]$Env)
    
    Write-LogInfo "Checking deployment status for $Env environment..."
    
    $composeFile = Get-ComposeFile -Env $Env
    
    docker-compose -f $composeFile ps
    
    Write-Host ""
    Write-LogInfo "Container health status:"
    docker-compose -f $composeFile ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}"
}

function View-ServiceLogs {
    param(
        [string]$Env,
        [string]$Svc
    )
    
    $composeFile = Get-ComposeFile -Env $Env
    $logArgs = @("-f", $composeFile, "logs", "-f")
    
    if ($Svc) {
        $logArgs += $Svc
    }
    
    & docker-compose @logArgs
}

function Stop-Services {
    param([string]$Env)
    
    Write-LogInfo "Stopping services for $Env environment..."
    
    $composeFile = Get-ComposeFile -Env $Env
    docker-compose -f $composeFile down
    
    Write-LogSuccess "Services stopped"
}

function Start-Services {
    param([string]$Env)
    
    Write-LogInfo "Starting services for $Env environment..."
    
    $composeFile = Get-ComposeFile -Env $Env
    docker-compose -f $composeFile up -d
    
    Write-LogSuccess "Services started"
}

function Invoke-Cleanup {
    param([string]$Env)
    
    Write-LogWarning "Cleaning up Docker resources for $Env environment..."
    
    $composeFile = Get-ComposeFile -Env $Env
    
    docker-compose -f $composeFile down -v --remove-orphans
    
    Write-LogInfo "Removing dangling images..."
    docker image prune -f
    
    Write-LogInfo "Removing unused volumes..."
    docker volume prune -f
    
    Write-LogSuccess "Cleanup completed"
}

switch ($Command) {
    "deploy" {
        Invoke-Deploy -Env $Environment -Ver $Version -Cache (-not $NoCache) -Migration (-not $SkipMigration)
    }
    "rollback" {
        Invoke-Rollback -Env $Environment -Ver $Version
    }
    "status" {
        Get-DeploymentStatus -Env $Environment
    }
    "logs" {
        View-ServiceLogs -Env $Environment -Svc $Service
    }
    "health" {
        Invoke-HealthCheck -Env $Environment
    }
    "stop" {
        Stop-Services -Env $Environment
    }
    "start" {
        Start-Services -Env $Environment
    }
    "clean" {
        Invoke-Cleanup -Env $Environment
    }
    "blue-green" {
        Invoke-BlueGreenDeploy -Env $Environment -Ver $Version
    }
}
