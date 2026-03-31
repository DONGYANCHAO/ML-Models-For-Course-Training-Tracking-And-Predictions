#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DOCKER_DIR="$PROJECT_ROOT/docker"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_usage() {
    echo "Usage: $0 [COMMAND] [ENVIRONMENT] [OPTIONS]"
    echo ""
    echo "Commands:"
    echo "  deploy      Deploy to specified environment"
    echo "  rollback    Rollback to previous version"
    echo "  status      Check deployment status"
    echo "  logs        View service logs"
    echo "  health      Run health checks"
    echo "  stop        Stop all services"
    echo "  clean       Clean up Docker resources"
    echo ""
    echo "Environments:"
    echo "  dev         Development environment"
    echo "  staging     Staging environment"
    echo "  prod        Production environment"
    echo ""
    echo "Options:"
    echo "  --version VERSION    Specify version tag (default: latest)"
    echo "  --no-cache          Build without cache"
    echo "  --blue-green        Use blue-green deployment"
    echo "  --skip-migration    Skip database migration"
    echo ""
    echo "Examples:"
    echo "  $0 deploy dev"
    echo "  $0 deploy staging --version v1.2.0"
    echo "  $0 deploy prod --blue-green"
    echo "  $0 rollback prod"
}

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install Docker first."
        exit 1
    fi
    
    if ! command -v docker-compose &> /dev/null; then
        log_error "Docker Compose is not installed. Please install Docker Compose first."
        exit 1
    fi
    
    log_success "Prerequisites check passed"
}

load_env_file() {
    local env=$1
    local env_file="$DOCKER_DIR/.env.$env"
    
    if [ -f "$env_file" ]; then
        log_info "Loading environment variables from $env_file"
        export $(grep -v '^#' "$env_file" | xargs)
    else
        log_warning "Environment file $env_file not found, using defaults"
    fi
}

run_database_migration() {
    local env=$1
    
    log_info "Running database migration for $env environment..."
    
    if [ "$env" == "prod" ]; then
        docker-compose -f "$DOCKER_DIR/docker-compose.prod.yml" run --rm training-service python migrations/migrate.py
    elif [ "$env" == "staging" ]; then
        docker-compose -f "$DOCKER_DIR/docker-compose.staging.yml" run --rm training-service python migrations/migrate.py
    else
        log_info "Skipping migration for development environment"
    fi
    
    log_success "Database migration completed"
}

deploy() {
    local env=$1
    local version=${2:-latest}
    local no_cache=${3:-false}
    local blue_green=${4:-false}
    local skip_migration=${5:-false}
    
    log_info "Starting deployment to $env environment (version: $version)"
    
    load_env_file "$env"
    check_prerequisites
    
    export VERSION="$version"
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    
    if [ ! -f "$compose_file" ]; then
        log_error "Compose file not found: $compose_file"
        exit 1
    fi
    
    if [ "$blue_green" == "true" ]; then
        blue_green_deploy "$env" "$version"
        return
    fi
    
    log_info "Pulling latest images..."
    docker-compose -f "$compose_file" pull
    
    if [ "$skip_migration" != "true" ]; then
        run_database_migration "$env"
    fi
    
    log_info "Building images..."
    local build_opts=""
    if [ "$no_cache" == "true" ]; then
        build_opts="--no-cache"
    fi
    docker-compose -f "$compose_file" build $build_opts
    
    log_info "Starting services..."
    docker-compose -f "$compose_file" up -d --remove-orphans
    
    log_info "Waiting for services to be healthy..."
    sleep 10
    
    if health_check "$env"; then
        log_success "Deployment completed successfully!"
    else
        log_error "Health check failed. Rolling back..."
        rollback "$env"
        exit 1
    fi
}

blue_green_deploy() {
    local env=$1
    local version=$2
    
    log_info "Starting blue-green deployment for $env environment..."
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    local current_color=$(get_current_color "$env")
    local new_color
    
    if [ "$current_color" == "blue" ]; then
        new_color="green"
    else
        new_color="blue"
    fi
    
    log_info "Current deployment: $current_color, deploying to: $new_color"
    
    export DEPLOYMENT_COLOR="$new_color"
    export VERSION="$version"
    
    log_info "Building and starting $new_color deployment..."
    docker-compose -f "$compose_file" -p "ml-$env-$new_color" up -d --build
    
    log_info "Waiting for $new_color deployment to be healthy..."
    sleep 15
    
    if health_check "$env" "ml-$env-$new_color"; then
        log_info "Switching traffic to $new_color deployment..."
        switch_traffic "$env" "$new_color"
        
        log_info "Stopping old $current_color deployment..."
        docker-compose -f "$compose_file" -p "ml-$env-$current_color" down
        
        log_success "Blue-green deployment completed successfully!"
    else
        log_error "Health check failed for $new_color deployment. Aborting..."
        docker-compose -f "$compose_file" -p "ml-$env-$new_color" down
        exit 1
    fi
}

get_current_color() {
    local env=$1
    local blue_running=$(docker ps --filter "name=ml-$env-blue" --format "{{.Names}}" | wc -l)
    
    if [ "$blue_running" -gt 0 ]; then
        echo "blue"
    else
        echo "green"
    fi
}

switch_traffic() {
    local env=$1
    local color=$2
    
    log_info "Updating load balancer configuration for $color deployment..."
    
    if [ "$env" == "prod" ]; then
        docker exec ml-nginx-prod nginx -s reload
    elif [ "$env" == "staging" ]; then
        docker exec ml-nginx-staging nginx -s reload
    fi
}

rollback() {
    local env=$1
    local version=${2:-previous}
    
    log_warning "Starting rollback for $env environment..."
    
    load_env_file "$env"
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    
    log_info "Getting previous version..."
    local previous_version=$(docker images --format "{{.Tag}}" ${REGISTRY:-ml-api} | grep -v latest | head -n 2 | tail -n 1)
    
    if [ -z "$previous_version" ]; then
        log_error "No previous version found for rollback"
        exit 1
    fi
    
    log_info "Rolling back to version: $previous_version"
    export VERSION="$previous_version"
    
    log_info "Stopping current services..."
    docker-compose -f "$compose_file" down
    
    log_info "Starting services with previous version..."
    docker-compose -f "$compose_file" up -d
    
    log_info "Waiting for services to be healthy..."
    sleep 10
    
    if health_check "$env"; then
        log_success "Rollback completed successfully!"
    else
        log_error "Rollback health check failed. Manual intervention required."
        exit 1
    fi
}

health_check() {
    local env=$1
    local project_name=${2:-}
    
    log_info "Running health checks..."
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    local compose_opts=""
    
    if [ -n "$project_name" ]; then
        compose_opts="-p $project_name"
    fi
    
    local api_health=$(docker-compose -f "$compose_file" $compose_opts exec -T api-service curl -sf http://localhost:8000/health 2>/dev/null && echo "OK" || echo "FAIL")
    local redis_health=$(docker-compose -f "$compose_file" $compose_opts exec -T redis redis-cli ping 2>/dev/null | grep -q PONG && echo "OK" || echo "FAIL")
    
    if [ "$api_health" == "OK" ] && [ "$redis_health" == "OK" ]; then
        log_success "All health checks passed"
        return 0
    else
        log_error "Health checks failed - API: $api_health, Redis: $redis_health"
        return 1
    fi
}

check_status() {
    local env=$1
    
    log_info "Checking deployment status for $env environment..."
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    
    docker-compose -f "$compose_file" ps
    
    echo ""
    log_info "Container health status:"
    docker-compose -f "$compose_file" ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}"
}

view_logs() {
    local env=$1
    local service=${2:-}
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    
    if [ -n "$service" ]; then
        docker-compose -f "$compose_file" logs -f "$service"
    else
        docker-compose -f "$compose_file" logs -f
    fi
}

stop_services() {
    local env=$1
    
    log_info "Stopping services for $env environment..."
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    docker-compose -f "$compose_file" down
    
    log_success "Services stopped"
}

clean_up() {
    local env=$1
    
    log_warning "Cleaning up Docker resources for $env environment..."
    
    local compose_file="$DOCKER_DIR/docker-compose.$env.yml"
    
    docker-compose -f "$compose_file" down -v --remove-orphans
    
    log_info "Removing dangling images..."
    docker image prune -f
    
    log_info "Removing unused volumes..."
    docker volume prune -f
    
    log_success "Cleanup completed"
}

main() {
    if [ $# -lt 2 ]; then
        print_usage
        exit 1
    fi
    
    local command=$1
    local environment=$2
    shift 2
    
    local version="latest"
    local no_cache=false
    local blue_green=false
    local skip_migration=false
    
    while [[ $# -gt 0 ]]; do
        case $1 in
            --version)
                version="$2"
                shift 2
                ;;
            --no-cache)
                no_cache=true
                shift
                ;;
            --blue-green)
                blue_green=true
                shift
                ;;
            --skip-migration)
                skip_migration=true
                shift
                ;;
            *)
                log_error "Unknown option: $1"
                print_usage
                exit 1
                ;;
        esac
    done
    
    case $command in
        deploy)
            deploy "$environment" "$version" "$no_cache" "$blue_green" "$skip_migration"
            ;;
        rollback)
            rollback "$environment"
            ;;
        status)
            check_status "$environment"
            ;;
        logs)
            view_logs "$environment" "${3:-}"
            ;;
        health)
            health_check "$environment"
            ;;
        stop)
            stop_services "$environment"
            ;;
        clean)
            clean_up "$environment"
            ;;
        *)
            log_error "Unknown command: $command"
            print_usage
            exit 1
            ;;
    esac
}

main "$@"
