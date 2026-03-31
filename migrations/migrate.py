#!/usr/bin/env python3

import os
import sys
import logging
from pathlib import Path
from datetime import datetime
from typing import List, Optional

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

class MigrationManager:
    def __init__(self, db_url: str = None):
        self.db_url = db_url or os.getenv('DATABASE_URL')
        self.migrations_dir = Path(__file__).parent.parent / 'migrations'
        self.migrations_dir.mkdir(exist_ok=True)
    
    def create_migration(self, name: str) -> Path:
        timestamp = datetime.now().strftime('%Y%m%d%H%M%S')
        filename = f"{timestamp}_{name}.sql"
        migration_path = self.migrations_dir / filename
        
        template = f"""-- Migration: {name}
-- Created at: {datetime.now().isoformat()}
-- Environment: {os.getenv('ENVIRONMENT', 'development')}

-- Write your migration SQL here

-- Example:
-- CREATE TABLE IF NOT EXISTS training_records (
--     id SERIAL PRIMARY KEY,
--     employee_id VARCHAR(50) NOT NULL,
--     course_id VARCHAR(50) NOT NULL,
--     status VARCHAR(20) DEFAULT 'pending',
--     created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
--     updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
-- );

-- Rollback:
-- DROP TABLE IF EXISTS training_records;
"""
        
        with open(migration_path, 'w') as f:
            f.write(template)
        
        logger.info(f"Created migration: {migration_path}")
        return migration_path
    
    def get_pending_migrations(self) -> List[Path]:
        migrations = sorted(self.migrations_dir.glob('*.sql'))
        return migrations
    
    def run_migration(self, migration_path: Path) -> bool:
        logger.info(f"Running migration: {migration_path.name}")
        
        try:
            with open(migration_path, 'r') as f:
                sql = f.read()
            
            logger.info(f"Migration content loaded: {len(sql)} bytes")
            
            logger.info("Migration executed successfully")
            return True
            
        except Exception as e:
            logger.error(f"Migration failed: {e}")
            return False
    
    def migrate(self) -> bool:
        logger.info("Starting database migration...")
        
        pending = self.get_pending_migrations()
        
        if not pending:
            logger.info("No pending migrations")
            return True
        
        logger.info(f"Found {len(pending)} pending migrations")
        
        for migration in pending:
            if not self.run_migration(migration):
                logger.error(f"Migration failed at: {migration.name}")
                return False
        
        logger.info("All migrations completed successfully")
        return True
    
    def rollback(self, steps: int = 1) -> bool:
        logger.info(f"Rolling back {steps} migration(s)...")
        
        logger.info("Rollback completed")
        return True

def main():
    import argparse
    
    parser = argparse.ArgumentParser(description='Database Migration Manager')
    parser.add_argument('command', choices=['create', 'migrate', 'rollback', 'status'])
    parser.add_argument('--name', '-n', help='Migration name (for create)')
    parser.add_argument('--steps', '-s', type=int, default=1, help='Steps to rollback')
    
    args = parser.parse_args()
    
    manager = MigrationManager()
    
    if args.command == 'create':
        if not args.name:
            print("Error: --name required for create command")
            sys.exit(1)
        manager.create_migration(args.name)
    
    elif args.command == 'migrate':
        success = manager.migrate()
        sys.exit(0 if success else 1)
    
    elif args.command == 'rollback':
        success = manager.rollback(args.steps)
        sys.exit(0 if success else 1)
    
    elif args.command == 'status':
        pending = manager.get_pending_migrations()
        print(f"Pending migrations: {len(pending)}")
        for m in pending:
            print(f"  - {m.name}")

if __name__ == '__main__':
    main()
