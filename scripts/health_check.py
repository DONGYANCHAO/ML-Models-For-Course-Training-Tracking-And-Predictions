#!/usr/bin/env python3

import os
import sys
import json
import time
import logging
import argparse
import subprocess
import requests
from pathlib import Path
from datetime import datetime
from typing import Dict, List, Optional, Tuple
from dataclasses import dataclass
from enum import Enum

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

class ServiceStatus(Enum):
    HEALTHY = "healthy"
    UNHEALTHY = "unhealthy"
    UNKNOWN = "unknown"

@dataclass
class HealthCheckResult:
    service_name: str
    status: ServiceStatus
    response_time: float
    message: str
    details: Optional[Dict] = None

class HealthChecker:
    def __init__(self, environment: str, config_path: str = None):
        self.environment = environment
        self.config_path = Path(config_path or os.path.dirname(__file__))
        self.results: List[HealthCheckResult] = []
        
        self.endpoints = {
            'dev': {
                'api': 'http://localhost:8000',
                'jupyter': 'http://localhost:8888',
                'redis': 'localhost:6379'
            },
            'staging': {
                'api': 'http://localhost:8000',
                'redis': 'localhost:6379'
            },
            'prod': {
                'api': 'http://localhost:8000',
                'redis': 'localhost:6379',
                'prometheus': 'http://localhost:9090',
                'grafana': 'http://localhost:3000'
            }
        }
    
    def check_api_health(self, base_url: str, timeout: int = 10) -> HealthCheckResult:
        start_time = time.time()
        
        try:
            response = requests.get(f"{base_url}/health", timeout=timeout)
            response_time = time.time() - start_time
            
            if response.status_code == 200:
                data = response.json()
                return HealthCheckResult(
                    service_name="API Service",
                    status=ServiceStatus.HEALTHY,
                    response_time=response_time,
                    message="API is responding normally",
                    details=data
                )
            else:
                return HealthCheckResult(
                    service_name="API Service",
                    status=ServiceStatus.UNHEALTHY,
                    response_time=response_time,
                    message=f"API returned status code {response.status_code}"
                )
        except requests.exceptions.Timeout:
            return HealthCheckResult(
                service_name="API Service",
                status=ServiceStatus.UNHEALTHY,
                response_time=timeout,
                message="API health check timed out"
            )
        except requests.exceptions.ConnectionError:
            return HealthCheckResult(
                service_name="API Service",
                status=ServiceStatus.UNHEALTHY,
                response_time=0,
                message="Cannot connect to API service"
            )
        except Exception as e:
            return HealthCheckResult(
                service_name="API Service",
                status=ServiceStatus.UNKNOWN,
                response_time=0,
                message=f"Unexpected error: {str(e)}"
            )
    
    def check_redis_health(self, host: str, port: int = 6379) -> HealthCheckResult:
        start_time = time.time()
        
        try:
            cmd = ['redis-cli', '-h', host, '-p', str(port), 'ping']
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=5)
            response_time = time.time() - start_time
            
            if result.returncode == 0 and 'PONG' in result.stdout:
                return HealthCheckResult(
                    service_name="Redis",
                    status=ServiceStatus.HEALTHY,
                    response_time=response_time,
                    message="Redis is responding normally"
                )
            else:
                return HealthCheckResult(
                    service_name="Redis",
                    status=ServiceStatus.UNHEALTHY,
                    response_time=response_time,
                    message=f"Redis returned: {result.stderr}"
                )
        except subprocess.TimeoutExpired:
            return HealthCheckResult(
                service_name="Redis",
                status=ServiceStatus.UNHEALTHY,
                response_time=5,
                message="Redis health check timed out"
            )
        except FileNotFoundError:
            return HealthCheckResult(
                service_name="Redis",
                status=ServiceStatus.UNKNOWN,
                response_time=0,
                message="redis-cli not found, checking via docker"
            )
        except Exception as e:
            return HealthCheckResult(
                service_name="Redis",
                status=ServiceStatus.UNKNOWN,
                response_time=0,
                message=f"Unexpected error: {str(e)}"
            )
    
    def check_docker_container_health(self, container_name: str) -> HealthCheckResult:
        start_time = time.time()
        
        try:
            cmd = ['docker', 'inspect', '--format', '{{.State.Health.Status}}', container_name]
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
            response_time = time.time() - start_time
            
            if result.returncode == 0:
                health_status = result.stdout.strip()
                
                if health_status == 'healthy':
                    return HealthCheckResult(
                        service_name=f"Container: {container_name}",
                        status=ServiceStatus.HEALTHY,
                        response_time=response_time,
                        message="Container is healthy"
                    )
                elif health_status == 'unhealthy':
                    return HealthCheckResult(
                        service_name=f"Container: {container_name}",
                        status=ServiceStatus.UNHEALTHY,
                        response_time=response_time,
                        message="Container is unhealthy"
                    )
                else:
                    return HealthCheckResult(
                        service_name=f"Container: {container_name}",
                        status=ServiceStatus.UNKNOWN,
                        response_time=response_time,
                        message=f"Container health status: {health_status}"
                    )
            else:
                return HealthCheckResult(
                    service_name=f"Container: {container_name}",
                    status=ServiceStatus.UNKNOWN,
                    response_time=response_time,
                    message=f"Container not found or error: {result.stderr}"
                )
        except Exception as e:
            return HealthCheckResult(
                service_name=f"Container: {container_name}",
                status=ServiceStatus.UNKNOWN,
                response_time=0,
                message=f"Unexpected error: {str(e)}"
            )
    
    def check_model_availability(self, api_url: str) -> HealthCheckResult:
        start_time = time.time()
        
        try:
            response = requests.get(f"{api_url}/models", timeout=10)
            response_time = time.time() - start_time
            
            if response.status_code == 200:
                models = response.json()
                model_count = len(models.get('models', []))
                
                if model_count > 0:
                    return HealthCheckResult(
                        service_name="ML Models",
                        status=ServiceStatus.HEALTHY,
                        response_time=response_time,
                        message=f"{model_count} models available",
                        details=models
                    )
                else:
                    return HealthCheckResult(
                        service_name="ML Models",
                        status=ServiceStatus.UNHEALTHY,
                        response_time=response_time,
                        message="No models loaded"
                    )
            else:
                return HealthCheckResult(
                    service_name="ML Models",
                    status=ServiceStatus.UNHEALTHY,
                    response_time=response_time,
                    message=f"Models endpoint returned {response.status_code}"
                )
        except Exception as e:
            return HealthCheckResult(
                service_name="ML Models",
                status=ServiceStatus.UNKNOWN,
                response_time=0,
                message=f"Cannot check models: {str(e)}"
            )
    
    def run_all_checks(self) -> Tuple[bool, List[HealthCheckResult]]:
        endpoints = self.endpoints.get(self.environment, {})
        self.results = []
        
        if 'api' in endpoints:
            self.results.append(self.check_api_health(endpoints['api']))
            self.results.append(self.check_model_availability(endpoints['api']))
        
        if 'redis' in endpoints:
            host, port = endpoints['redis'].split(':') if ':' in endpoints['redis'] else (endpoints['redis'], 6379)
            self.results.append(self.check_redis_health(host, int(port)))
        
        containers = self._get_containers_for_environment()
        for container in containers:
            self.results.append(self.check_docker_container_health(container))
        
        all_healthy = all(r.status == ServiceStatus.HEALTHY for r in self.results)
        return all_healthy, self.results
    
    def _get_containers_for_environment(self) -> List[str]:
        base_names = ['api-service', 'redis']
        
        if self.environment == 'dev':
            base_names.extend(['jupyter', 'training-service'])
        elif self.environment == 'prod':
            base_names.extend(['nginx', 'prometheus', 'grafana'])
        
        return [f"ml-{name}-{self.environment}" for name in base_names]
    
    def print_report(self):
        print("\n" + "=" * 60)
        print(f"Health Check Report - {self.environment.upper()}")
        print(f"Timestamp: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
        print("=" * 60)
        
        for result in self.results:
            status_icon = {
                ServiceStatus.HEALTHY: "✓",
                ServiceStatus.UNHEALTHY: "✗",
                ServiceStatus.UNKNOWN: "?"
            }.get(result.status, "?")
            
            status_color = {
                ServiceStatus.HEALTHY: "\033[92m",
                ServiceStatus.UNHEALTHY: "\033[91m",
                ServiceStatus.UNKNOWN: "\033[93m"
            }.get(result.status, "")
            
            print(f"\n{status_color}{status_icon}\033[0m {result.service_name}")
            print(f"   Status: {result.status.value}")
            print(f"   Response Time: {result.response_time:.3f}s")
            print(f"   Message: {result.message}")
            
            if result.details:
                print(f"   Details: {json.dumps(result.details, indent=6)}")
        
        print("\n" + "-" * 60)
        
        healthy_count = sum(1 for r in self.results if r.status == ServiceStatus.HEALTHY)
        total_count = len(self.results)
        
        print(f"\nSummary: {healthy_count}/{total_count} services healthy")
        
        if healthy_count == total_count:
            print("\033[92mAll systems operational\033[0m")
        else:
            print("\033[91mSome services are experiencing issues\033[0m")
        
        print("=" * 60 + "\n")
    
    def export_metrics(self, output_file: str = None):
        metrics = {
            'timestamp': datetime.now().isoformat(),
            'environment': self.environment,
            'services': [
                {
                    'name': r.service_name,
                    'status': r.status.value,
                    'response_time': r.response_time,
                    'message': r.message
                }
                for r in self.results
            ],
            'summary': {
                'total': len(self.results),
                'healthy': sum(1 for r in self.results if r.status == ServiceStatus.HEALTHY),
                'unhealthy': sum(1 for r in self.results if r.status == ServiceStatus.UNHEALTHY),
                'unknown': sum(1 for r in self.results if r.status == ServiceStatus.UNKNOWN)
            }
        }
        
        if output_file:
            with open(output_file, 'w') as f:
                json.dump(metrics, f, indent=2)
            logger.info(f"Metrics exported to {output_file}")
        
        return metrics


def main():
    parser = argparse.ArgumentParser(description='ML Training Health Checker')
    parser.add_argument('environment', choices=['dev', 'staging', 'prod'], help='Environment to check')
    parser.add_argument('--output', '-o', help='Output file for metrics (JSON)')
    parser.add_argument('--watch', '-w', action='store_true', help='Continuously monitor')
    parser.add_argument('--interval', '-i', type=int, default=30, help='Check interval in seconds')
    parser.add_argument('--alert', '-a', action='store_true', help='Send alerts on failure')
    
    args = parser.parse_args()
    
    checker = HealthChecker(args.environment)
    
    if args.watch:
        logger.info(f"Starting continuous monitoring (interval: {args.interval}s)")
        try:
            while True:
                all_healthy, results = checker.run_all_checks()
                checker.print_report()
                
                if not all_healthy and args.alert:
                    logger.warning("Health check failed - alert would be sent here")
                
                time.sleep(args.interval)
        except KeyboardInterrupt:
            logger.info("Monitoring stopped by user")
    else:
        all_healthy, results = checker.run_all_checks()
        checker.print_report()
        
        if args.output:
            checker.export_metrics(args.output)
        
        sys.exit(0 if all_healthy else 1)


if __name__ == '__main__':
    main()
