#!/usr/bin/env python3

import os
import sys
import json
import time
import logging
import argparse
import subprocess
from pathlib import Path
from datetime import datetime
from typing import Optional, Dict, List

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

class DeploymentManager:
    def __init__(self, environment: str, config_dir: str = None):
        self.environment = environment
        self.config_dir = Path(config_dir or os.path.dirname(__file__))
        self.project_root = self.config_dir.parent
        self.docker_dir = self.project_root / "docker"
        self.backup_dir = self.project_root / "backups"
        self.backup_dir.mkdir(exist_ok=True)
        
        self.colors = {
            'red': '\033[0;31m',
            'green': '\033[0;32m',
            'yellow': '\033[1;33m',
            'blue': '\033[0;34m',
            'nc': '\033[0m'
        }
    
    def log(self, level: str, message: str):
        color = self.colors.get(level, '')
        nc = self.colors['nc']
        print(f"{color}[{level.upper()}]{nc} {message}")
    
    def load_env_config(self) -> Dict:
        env_file = self.docker_dir / f".env.{self.environment}"
        config = {}
        
        if env_file.exists():
            with open(env_file, 'r') as f:
                for line in f:
                    line = line.strip()
                    if line and not line.startswith('#') and '=' in line:
                        key, value = line.split('=', 1)
                        config[key.strip()] = value.strip()
        
        return config
    
    def run_command(self, cmd: List[str], check: bool = True) -> subprocess.CompletedProcess:
        logger.info(f"Running command: {' '.join(cmd)}")
        return subprocess.run(cmd, check=check, capture_output=True, text=True)
    
    def check_prerequisites(self) -> bool:
        self.log('blue', 'Checking prerequisites...')
        
        try:
            self.run_command(['docker', '--version'])
            self.run_command(['docker-compose', '--version'])
            self.log('green', 'Prerequisites check passed')
            return True
        except subprocess.CalledProcessError as e:
            self.log('red', f'Prerequisites check failed: {e}')
            return False
    
    def get_compose_file(self) -> Path:
        return self.docker_dir / f"docker-compose.{self.environment}.yml"
    
    def build_images(self, no_cache: bool = False) -> bool:
        self.log('blue', 'Building Docker images...')
        
        compose_file = self.get_compose_file()
        cmd = ['docker-compose', '-f', str(compose_file), 'build']
        
        if no_cache:
            cmd.append('--no-cache')
        
        try:
            self.run_command(cmd)
            self.log('green', 'Images built successfully')
            return True
        except subprocess.CalledProcessError as e:
            self.log('red', f'Build failed: {e.stderr}')
            return False
    
    def pull_images(self) -> bool:
        self.log('blue', 'Pulling Docker images...')
        
        compose_file = self.get_compose_file()
        cmd = ['docker-compose', '-f', str(compose_file), 'pull']
        
        try:
            self.run_command(cmd)
            self.log('green', 'Images pulled successfully')
            return True
        except subprocess.CalledProcessError as e:
            self.log('red', f'Pull failed: {e.stderr}')
            return False
    
    def start_services(self) -> bool:
        self.log('blue', 'Starting services...')
        
        compose_file = self.get_compose_file()
        cmd = ['docker-compose', '-f', str(compose_file), 'up', '-d', '--remove-orphans']
        
        try:
            self.run_command(cmd)
            self.log('green', 'Services started successfully')
            return True
        except subprocess.CalledProcessError as e:
            self.log('red', f'Start failed: {e.stderr}')
            return False
    
    def stop_services(self) -> bool:
        self.log('blue', 'Stopping services...')
        
        compose_file = self.get_compose_file()
        cmd = ['docker-compose', '-f', str(compose_file), 'down']
        
        try:
            self.run_command(cmd)
            self.log('green', 'Services stopped successfully')
            return True
        except subprocess.CalledProcessError as e:
            self.log('red', f'Stop failed: {e.stderr}')
            return False
    
    def health_check(self, timeout: int = 60, interval: int = 5) -> bool:
        self.log('blue', 'Running health checks...')
        
        start_time = time.time()
        
        while time.time() - start_time < timeout:
            try:
                result = self.run_command(
                    ['docker-compose', '-f', str(self.get_compose_file()), 'ps', '--format', 'json'],
                    check=False
                )
                
                if result.returncode == 0:
                    services = json.loads(result.stdout) if result.stdout else []
                    all_healthy = True
                    
                    for service in services:
                        health = service.get('Health', '')
                        if health and health != 'healthy':
                            all_healthy = False
                            break
                    
                    if all_healthy:
                        self.log('green', 'All services are healthy')
                        return True
                
                time.sleep(interval)
                
            except Exception as e:
                logger.debug(f"Health check attempt: {e}")
                time.sleep(interval)
        
        self.log('red', 'Health check timeout')
        return False
    
    def create_backup(self) -> Optional[str]:
        timestamp = datetime.now().strftime('%Y%m%d_%H%M%S')
        backup_name = f"backup_{self.environment}_{timestamp}"
        backup_path = self.backup_dir / backup_name
        
        self.log('blue', f'Creating backup: {backup_name}')
        
        try:
            backup_path.mkdir(parents=True, exist_ok=True)
            
            compose_file = self.get_compose_file()
            cmd = ['docker-compose', '-f', str(compose_file), 'exec', '-T', 'api-service', 
                   'python', '-c', 'import model_manager; model_manager.export_models()']
            
            result = self.run_command(cmd, check=False)
            
            if result.returncode == 0:
                models_backup = backup_path / 'models'
                models_backup.mkdir(exist_ok=True)
                
                self.run_command([
                    'docker', 'cp', 
                    f'ml-api-{self.environment}:/app/models/.',
                    str(models_backup)
                ])
            
            self.log('green', f'Backup created: {backup_name}')
            return backup_name
            
        except Exception as e:
            self.log('red', f'Backup failed: {e}')
            return None
    
    def restore_backup(self, backup_name: str) -> bool:
        backup_path = self.backup_dir / backup_name
        
        if not backup_path.exists():
            self.log('red', f'Backup not found: {backup_name}')
            return False
        
        self.log('blue', f'Restoring backup: {backup_name}')
        
        try:
            models_backup = backup_path / 'models'
            
            if models_backup.exists():
                self.run_command([
                    'docker', 'cp',
                    str(models_backup),
                    f'ml-api-{self.environment}:/app/models/'
                ])
            
            self.log('green', 'Backup restored successfully')
            return True
            
        except Exception as e:
            self.log('red', f'Restore failed: {e}')
            return False
    
    def list_backups(self) -> List[str]:
        backups = []
        
        if self.backup_dir.exists():
            for item in sorted(self.backup_dir.iterdir(), reverse=True):
                if item.is_dir() and item.name.startswith('backup_'):
                    backups.append(item.name)
        
        return backups
    
    def rollback(self, version: Optional[str] = None) -> bool:
        self.log('yellow', 'Starting rollback...')
        
        backup = self.create_backup()
        
        if not self.stop_services():
            return False
        
        if version:
            os.environ['VERSION'] = version
        else:
            backups = self.list_backups()
            if backups:
                latest_backup = backups[0]
                if not self.restore_backup(latest_backup):
                    return False
        
        if not self.start_services():
            return False
        
        if not self.health_check():
            self.log('red', 'Rollback health check failed')
            return False
        
        self.log('green', 'Rollback completed successfully')
        return True
    
    def blue_green_deploy(self, version: str = 'latest') -> bool:
        self.log('blue', 'Starting blue-green deployment...')
        
        current_color = self._get_current_color()
        new_color = 'green' if current_color == 'blue' else 'blue'
        
        self.log('blue', f'Current: {current_color}, Deploying to: {new_color}')
        
        os.environ['DEPLOYMENT_COLOR'] = new_color
        os.environ['VERSION'] = version
        
        project_name = f'ml-{self.environment}-{new_color}'
        compose_file = self.get_compose_file()
        
        cmd = ['docker-compose', '-f', str(compose_file), '-p', project_name, 'up', '-d', '--build']
        
        try:
            self.run_command(cmd)
        except subprocess.CalledProcessError as e:
            self.log('red', f'Deployment failed: {e.stderr}')
            return False
        
        time.sleep(15)
        
        if not self.health_check():
            self.log('red', 'New deployment health check failed')
            self.run_command(['docker-compose', '-f', str(compose_file), '-p', project_name, 'down'])
            return False
        
        self._switch_traffic(new_color)
        
        old_project = f'ml-{self.environment}-{current_color}'
        self.run_command(['docker-compose', '-f', str(compose_file), '-p', old_project, 'down'])
        
        self.log('green', 'Blue-green deployment completed')
        return True
    
    def _get_current_color(self) -> str:
        try:
            result = self.run_command(
                ['docker', 'ps', '--filter', f'name=ml-{self.environment}-blue', '--format', '{{.Names}}'],
                check=False
            )
            
            if result.stdout.strip():
                return 'blue'
            return 'green'
        except:
            return 'blue'
    
    def _switch_traffic(self, color: str):
        self.log('blue', f'Switching traffic to {color} deployment...')
        
        try:
            self.run_command([
                'docker', 'exec', f'ml-nginx-{self.environment}',
                'nginx', '-s', 'reload'
            ])
        except subprocess.CalledProcessError:
            pass
    
    def get_status(self) -> Dict:
        compose_file = self.get_compose_file()
        
        try:
            result = self.run_command(
                ['docker-compose', '-f', str(compose_file), 'ps', '--format', 'json'],
                check=False
            )
            
            services = []
            if result.returncode == 0 and result.stdout:
                for line in result.stdout.strip().split('\n'):
                    if line:
                        services.append(json.loads(line))
            
            return {
                'environment': self.environment,
                'services': services,
                'healthy': all(s.get('Health') == 'healthy' for s in services if s.get('Health'))
            }
        except Exception as e:
            return {'error': str(e)}
    
    def view_logs(self, service: Optional[str] = None, follow: bool = True):
        compose_file = self.get_compose_file()
        cmd = ['docker-compose', '-f', str(compose_file), 'logs']
        
        if follow:
            cmd.append('-f')
        
        if service:
            cmd.append(service)
        
        try:
            subprocess.run(cmd)
        except KeyboardInterrupt:
            pass


def main():
    parser = argparse.ArgumentParser(description='ML Training Deployment Manager')
    parser.add_argument('command', choices=[
        'deploy', 'rollback', 'status', 'logs', 'stop', 'start',
        'health', 'backup', 'restore', 'list-backups', 'blue-green'
    ])
    parser.add_argument('environment', choices=['dev', 'staging', 'prod'])
    parser.add_argument('--version', default='latest', help='Version tag')
    parser.add_argument('--no-cache', action='store_true', help='Build without cache')
    parser.add_argument('--service', help='Specific service for logs')
    parser.add_argument('--backup', help='Backup name for restore')
    parser.add_argument('--timeout', type=int, default=60, help='Health check timeout')
    
    args = parser.parse_args()
    
    manager = DeploymentManager(args.environment)
    
    if not manager.check_prerequisites():
        sys.exit(1)
    
    commands = {
        'deploy': lambda: manager.build_images(args.no_cache) and manager.start_services() and manager.health_check(args.timeout),
        'rollback': lambda: manager.rollback(args.version),
        'status': lambda: print(json.dumps(manager.get_status(), indent=2)),
        'logs': lambda: manager.view_logs(args.service),
        'stop': lambda: manager.stop_services(),
        'start': lambda: manager.start_services() and manager.health_check(args.timeout),
        'health': lambda: manager.health_check(args.timeout),
        'backup': lambda: manager.create_backup(),
        'restore': lambda: manager.restore_backup(args.backup) if args.backup else False,
        'list-backups': lambda: print('\n'.join(manager.list_backups())),
        'blue-green': lambda: manager.blue_green_deploy(args.version)
    }
    
    success = commands[args.command]()
    sys.exit(0 if success else 1)


if __name__ == '__main__':
    main()
