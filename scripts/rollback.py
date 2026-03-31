#!/usr/bin/env python3

import os
import sys
import json
import time
import logging
import argparse
import subprocess
import shutil
from pathlib import Path
from datetime import datetime
from typing import Optional, List, Dict
from dataclasses import dataclass

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

@dataclass
class BackupInfo:
    name: str
    path: Path
    created_at: datetime
    size: int
    version: str

class RollbackManager:
    def __init__(self, environment: str, project_root: str = None):
        self.environment = environment
        self.project_root = Path(project_root or os.path.dirname(__file__)).parent
        self.docker_dir = self.project_root / "docker"
        self.backup_dir = self.project_root / "backups" / environment
        self.backup_dir.mkdir(parents=True, exist_ok=True)
        
        self.compose_file = self.docker_dir / f"docker-compose.{environment}.yml"
    
    def log(self, level: str, message: str):
        colors = {
            'info': '\033[0;34m',
            'success': '\033[0;32m',
            'warning': '\033[1;33m',
            'error': '\033[0;31m'
        }
        color = colors.get(level, '')
        nc = '\033[0m'
        print(f"{color}[{level.upper()}]{nc} {message}")
    
    def run_command(self, cmd: List[str], check: bool = True) -> subprocess.CompletedProcess:
        logger.debug(f"Running: {' '.join(cmd)}")
        return subprocess.run(cmd, check=check, capture_output=True, text=True)
    
    def create_backup(self, version: str = None) -> Optional[BackupInfo]:
        timestamp = datetime.now().strftime('%Y%m%d_%H%M%S')
        version = version or os.environ.get('VERSION', 'latest')
        backup_name = f"backup_{timestamp}_{version}"
        backup_path = self.backup_dir / backup_name
        
        self.log('info', f"Creating backup: {backup_name}")
        
        try:
            backup_path.mkdir(parents=True, exist_ok=True)
            
            models_backup = backup_path / "models"
            models_backup.mkdir(exist_ok=True)
            
            container_name = f"ml-api-{self.environment}"
            
            result = self.run_command(
                ['docker', 'exec', container_name, 'ls', '/app/models'],
                check=False
            )
            
            if result.returncode == 0:
                self.run_command([
                    'docker', 'cp',
                    f'{container_name}:/app/models/.',
                    str(models_backup)
                ], check=False)
            
            config_backup = backup_path / "config"
            config_backup.mkdir(exist_ok=True)
            
            env_file = self.docker_dir / f".env.{self.environment}"
            if env_file.exists():
                shutil.copy(env_file, config_backup / ".env")
            
            metadata = {
                'name': backup_name,
                'version': version,
                'environment': self.environment,
                'created_at': timestamp,
                'services': self._get_running_services()
            }
            
            with open(backup_path / "metadata.json", 'w') as f:
                json.dump(metadata, f, indent=2)
            
            total_size = sum(f.stat().st_size for f in backup_path.rglob('*') if f.is_file())
            
            backup_info = BackupInfo(
                name=backup_name,
                path=backup_path,
                created_at=datetime.now(),
                size=total_size,
                version=version
            )
            
            self.log('success', f"Backup created successfully: {backup_name}")
            return backup_info
            
        except Exception as e:
            self.log('error', f"Backup creation failed: {e}")
            if backup_path.exists():
                shutil.rmtree(backup_path)
            return None
    
    def list_backups(self) -> List[BackupInfo]:
        backups = []
        
        for backup_dir in sorted(self.backup_dir.iterdir(), reverse=True):
            if backup_dir.is_dir() and backup_dir.name.startswith('backup_'):
                metadata_file = backup_dir / "metadata.json"
                
                if metadata_file.exists():
                    with open(metadata_file, 'r') as f:
                        metadata = json.load(f)
                    
                    total_size = sum(f.stat().st_size for f in backup_dir.rglob('*') if f.is_file())
                    
                    backups.append(BackupInfo(
                        name=backup_dir.name,
                        path=backup_dir,
                        created_at=datetime.strptime(metadata.get('created_at', '19700101_000000'), '%Y%m%d_%H%M%S'),
                        size=total_size,
                        version=metadata.get('version', 'unknown')
                    ))
        
        return backups
    
    def restore_backup(self, backup_name: str) -> bool:
        backup_path = self.backup_dir / backup_name
        
        if not backup_path.exists():
            self.log('error', f"Backup not found: {backup_name}")
            return False
        
        self.log('info', f"Restoring backup: {backup_name}")
        
        try:
            metadata_file = backup_path / "metadata.json"
            if metadata_file.exists():
                with open(metadata_file, 'r') as f:
                    metadata = json.load(f)
                self.log('info', f"Backup version: {metadata.get('version', 'unknown')}")
                self.log('info', f"Created at: {metadata.get('created_at', 'unknown')}")
            
            models_backup = backup_path / "models"
            container_name = f"ml-api-{self.environment}"
            
            if models_backup.exists() and list(models_backup.iterdir()):
                self.log('info', "Restoring models...")
                
                self.run_command([
                    'docker', 'exec', container_name, 'rm', '-rf', '/app/models/*'
                ], check=False)
                
                self.run_command([
                    'docker', 'cp',
                    str(models_backup) + '/.',
                    f'{container_name}:/app/models/'
                ])
            
            config_backup = backup_path / "config"
            if config_backup.exists():
                env_backup = config_backup / ".env"
                if env_backup.exists():
                    env_target = self.docker_dir / f".env.{self.environment}"
                    shutil.copy(env_backup, env_target)
                    self.log('info', "Configuration restored")
            
            self.run_command([
                'docker', 'restart', container_name
            ])
            
            self.log('success', "Backup restored successfully")
            return True
            
        except Exception as e:
            self.log('error', f"Restore failed: {e}")
            return False
    
    def rollback(self, backup_name: str = None, version: str = None) -> bool:
        self.log('warning', f"Starting rollback for {self.environment} environment...")
        
        current_backup = self.create_backup()
        if current_backup:
            self.log('info', f"Current state backed up as: {current_backup.name}")
        
        if backup_name:
            return self.restore_backup(backup_name)
        
        if version:
            self.log('info', f"Rolling back to version: {version}")
            os.environ['VERSION'] = version
            
            self.log('info', "Stopping current services...")
            self.run_command(['docker-compose', '-f', str(self.compose_file), 'down'])
            
            self.log('info', "Starting services with previous version...")
            self.run_command(['docker-compose', '-f', str(self.compose_file), 'up', '-d'])
            
            time.sleep(10)
            
            if self._verify_health():
                self.log('success', "Rollback completed successfully")
                return True
            else:
                self.log('error', "Rollback verification failed")
                return False
        
        backups = self.list_backups()
        if not backups:
            self.log('error', "No backups available for rollback")
            return False
        
        latest_backup = backups[0]
        self.log('info', f"Using latest backup: {latest_backup.name}")
        
        return self.restore_backup(latest_backup.name)
    
    def _get_running_services(self) -> List[str]:
        try:
            result = self.run_command(
                ['docker-compose', '-f', str(self.compose_file), 'ps', '--services'],
                check=False
            )
            return result.stdout.strip().split('\n') if result.stdout else []
        except:
            return []
    
    def _verify_health(self, timeout: int = 60) -> bool:
        self.log('info', "Verifying service health...")
        
        start_time = time.time()
        
        while time.time() - start_time < timeout:
            try:
                result = self.run_command(
                    ['docker-compose', '-f', str(self.compose_file), 'exec', '-T', 
                     'api-service', 'curl', '-sf', 'http://localhost:8000/health'],
                    check=False
                )
                
                if result.returncode == 0:
                    self.log('success', "Health verification passed")
                    return True
                
            except:
                pass
            
            time.sleep(5)
        
        return False
    
    def cleanup_old_backups(self, keep_count: int = 10) -> int:
        self.log('info', f"Cleaning up old backups (keeping {keep_count} latest)...")
        
        backups = self.list_backups()
        removed_count = 0
        
        for backup in backups[keep_count:]:
            try:
                shutil.rmtree(backup.path)
                self.log('info', f"Removed old backup: {backup.name}")
                removed_count += 1
            except Exception as e:
                self.log('error', f"Failed to remove {backup.name}: {e}")
        
        return removed_count
    
    def print_backup_list(self):
        backups = self.list_backups()
        
        if not backups:
            print("No backups found")
            return
        
        print("\n" + "=" * 80)
        print(f"Backups for {self.environment.upper()} environment")
        print("=" * 80)
        
        for i, backup in enumerate(backups, 1):
            size_mb = backup.size / (1024 * 1024)
            print(f"\n{i}. {backup.name}")
            print(f"   Version: {backup.version}")
            print(f"   Created: {backup.created_at.strftime('%Y-%m-%d %H:%M:%S')}")
            print(f"   Size: {size_mb:.2f} MB")
        
        print("\n" + "=" * 80 + "\n")


def main():
    parser = argparse.ArgumentParser(description='ML Training Rollback Manager')
    parser.add_argument('command', choices=['backup', 'restore', 'rollback', 'list', 'cleanup'])
    parser.add_argument('environment', choices=['dev', 'staging', 'prod'])
    parser.add_argument('--backup', '-b', help='Backup name to restore')
    parser.add_argument('--version', '-v', help='Version to rollback to')
    parser.add_argument('--keep', '-k', type=int, default=10, help='Number of backups to keep')
    
    args = parser.parse_args()
    
    manager = RollbackManager(args.environment)
    
    if args.command == 'backup':
        backup = manager.create_backup(args.version)
        sys.exit(0 if backup else 1)
    
    elif args.command == 'restore':
        if not args.backup:
            print("Error: --backup argument required for restore")
            sys.exit(1)
        success = manager.restore_backup(args.backup)
        sys.exit(0 if success else 1)
    
    elif args.command == 'rollback':
        success = manager.rollback(args.backup, args.version)
        sys.exit(0 if success else 1)
    
    elif args.command == 'list':
        manager.print_backup_list()
    
    elif args.command == 'cleanup':
        removed = manager.cleanup_old_backups(args.keep)
        print(f"Removed {removed} old backups")


if __name__ == '__main__':
    main()
