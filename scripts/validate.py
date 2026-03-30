#!/usr/bin/env python3
"""
ML模型平台验证脚本
跨平台验证工具，用于检查配置完整性和服务可用性

功能:
1. 检查所有必要文件是否存在
2. 验证配置文件格式是否正确
3. 检查Docker环境可用性
4. 测试服务连接性
5. 验证API功能

用法:
    python scripts/validate.py
    python scripts/validate.py --check-config
    python scripts/validate.py --test-api
"""

import os
import sys
import json
import subprocess
import argparse
import time
import re
from pathlib import Path
from typing import Dict, List, Tuple, Optional

try:
    import yaml
    YAML_AVAILABLE = True
except ImportError:
    YAML_AVAILABLE = False

try:
    import requests
    REQUESTS_AVAILABLE = True
except ImportError:
    REQUESTS_AVAILABLE = False


class Colors:
    """终端颜色输出"""
    GREEN = '\033[92m'
    RED = '\033[91m'
    YELLOW = '\033[93m'
    CYAN = '\033[96m'
    BOLD = '\033[1m'
    RESET = '\033[0m'


class ValidationResult:
    """验证结果统计"""
    def __init__(self):
        self.passed = 0
        self.failed = 0
        self.warnings = 0
        self.results: List[Dict] = []

    def add_pass(self, category: str, name: str, details: str = ""):
        self.passed += 1
        self.results.append({
            "category": category,
            "name": name,
            "status": "PASS",
            "details": details
        })
        self._print_result("PASS", category, name)

    def add_fail(self, category: str, name: str, details: str = ""):
        self.failed += 1
        self.results.append({
            "category": category,
            "name": name,
            "status": "FAIL",
            "details": details
        })
        self._print_result("FAIL", category, name)

    def add_warn(self, category: str, name: str, details: str = ""):
        self.warnings += 1
        self.results.append({
            "category": category,
            "name": name,
            "status": "WARN",
            "details": details
        })
        self._print_result("WARN", category, name)

    def _print_result(self, status: str, category: str, name: str):
        color = Colors.GREEN if status == "PASS" else Colors.RED if status == "FAIL" else Colors.YELLOW
        status_icon = "✓" if status == "PASS" else "✗" if status == "FAIL" else "!"
        print(f"  {color}[{status_icon}] {Colors.RESET}{category}: {name}")


class Validator:
    def __init__(self, base_dir: Optional[str] = None):
        self.base_dir = Path(base_dir or os.getcwd()).resolve()
        self.result = ValidationResult()
        print(f"\n{Colors.CYAN}验证根目录: {self.base_dir}{Colors.RESET}\n")

    def _check_file_exists(self, file_path: str, category: str) -> bool:
        """检查文件是否存在"""
        full_path = self.base_dir / file_path
        exists = full_path.exists() and full_path.is_file()
        if exists:
            self.result.add_pass(category, f"{file_path} 存在")
        else:
            self.result.add_fail(category, f"{file_path} 存在", f"文件不存在: {full_path}")
        return exists

    def _check_dir_exists(self, dir_path: str, category: str, create: bool = False) -> bool:
        """检查目录是否存在"""
        full_path = self.base_dir / dir_path
        exists = full_path.exists() and full_path.is_dir()
        if exists:
            self.result.add_pass(category, f"{dir_path} 目录存在")
        else:
            if create:
                full_path.mkdir(parents=True, exist_ok=True)
                self.result.add_warn(category, f"{dir_path} 目录已自动创建")
            else:
                self.result.add_fail(category, f"{dir_path} 目录存在", f"目录不存在: {full_path}")
        return exists

    def check_required_files(self):
        """检查必要文件是否存在"""
        print(f"\n{Colors.BOLD}📁 检查必要文件{Colors.RESET}")
        print("-" * 50)

        category = "文件检查"

        # Docker相关文件
        docker_files = [
            "Dockerfile.train",
            "Dockerfile.api",
            "docker-compose.yml",
            "pip.conf",
            ".docker/daemon.json"
        ]

        for f in docker_files:
            self._check_file_exists(f, category)

        # Nginx配置
        nginx_files = [
            "nginx/nginx.conf",
            "nginx/conf.d/api.conf"
        ]
        for f in nginx_files:
            self._check_file_exists(f, category)

        # API服务
        self._check_file_exists("api/main.py", category)

        # 脚本文件
        script_files = [
            "scripts/deploy.sh",
            "scripts/deploy.ps1",
            "scripts/health_check.sh",
            "scripts/rollback.sh",
            "scripts/test_verification.ps1"
        ]
        for f in script_files:
            self._check_file_exists(f, category)

        # 环境配置
        env_files = [
            "env/.env.example",
            "env/.env.dev"
        ]
        for f in env_files:
            self._check_file_exists(f, category)

        # 数据目录（不存在则创建）
        data_dirs = [
            "models",
            "logs",
            "backups",
            "storage",
            "test_reports"
        ]
        for d in data_dirs:
            self._check_dir_exists(d, category, create=True)

    def validate_docker_compose(self):
        """验证docker-compose.yml配置"""
        print(f"\n{Colors.BOLD}🐳 验证Docker Compose配置{Colors.RESET}")
        print("-" * 50)

        category = "Docker配置"

        compose_file = self.base_dir / "docker-compose.yml"
        if not compose_file.exists():
            self.result.add_fail(category, "docker-compose.yml存在", "文件不存在")
            return

        # 语法验证
        try:
            result = subprocess.run(
                ["docker-compose", "config", "-q"],
                cwd=self.base_dir,
                capture_output=True,
                text=True,
                timeout=30
            )
            if result.returncode == 0:
                self.result.add_pass(category, "配置语法验证")
            else:
                self.result.add_fail(category, "配置语法验证", f"错误: {result.stderr}")
        except subprocess.TimeoutExpired:
            self.result.add_fail(category, "配置语法验证", "超时")
        except Exception as e:
            self.result.add_fail(category, "配置语法验证", f"异常: {e}")

        # 检查关键配置
        with open(compose_file, 'r', encoding='utf-8') as f:
            content = f.read()

        # 检查服务定义
        required_services = ["api", "jupyter", "nginx"]
        for service in required_services:
            if f"  {service}:" in content:
                self.result.add_pass(category, f"包含 {service} 服务定义")
            else:
                self.result.add_warn(category, f"包含 {service} 服务定义")

    def validate_dockerfiles(self):
        """验证Dockerfile配置"""
        print(f"\n{Colors.BOLD}📄 验证Dockerfile配置{Colors.RESET}")
        print("-" * 50)

        category = "Dockerfile"

        dockerfiles = [
            ("Dockerfile.train", "训练环境"),
            ("Dockerfile.api", "API服务")
        ]

        for df_name, df_type in dockerfiles:
            df_path = self.base_dir / df_name
            if not df_path.exists():
                continue

            with open(df_path, 'r', encoding='utf-8') as f:
                content = f.read()

            # 检查基础镜像
            python_match = re.search(r'FROM python:([\d\.]+)', content)
            if python_match:
                version = python_match.group(1)
                if version >= "3.8":
                    self.result.add_pass(category, f"{df_name} Python版本 (>=3.8)")
                else:
                    self.result.add_warn(category, f"{df_name} Python版本 (>=3.8)", f"当前版本: {version}")
            else:
                self.result.add_warn(category, f"{df_name} Python基础镜像")

            # 检查国内源配置
            if "pypi.tuna.tsinghua.edu.cn" in content or "mirrors.aliyun.com" in content:
                self.result.add_pass(category, f"{df_name} 国内源配置")
            else:
                self.result.add_warn(category, f"{df_name} 国内源配置", "建议配置国内源加速")

    def check_docker_environment(self):
        """检查Docker环境"""
        print(f"\n{Colors.BOLD}🐋 检查Docker环境{Colors.RESET}")
        print("-" * 50)

        category = "Docker环境"

        # 检查Docker是否安装
        try:
            result = subprocess.run(
                ["docker", "--version"],
                capture_output=True,
                text=True,
                timeout=10
            )
            if result.returncode == 0:
                version = result.stdout.strip()
                self.result.add_pass(category, f"Docker已安装: {version}")
            else:
                self.result.add_fail(category, "Docker已安装")
        except Exception as e:
            self.result.add_fail(category, "Docker已安装", f"未找到docker命令: {e}")

        # 检查Docker Compose
        try:
            result = subprocess.run(
                ["docker-compose", "--version"],
                capture_output=True,
                text=True,
                timeout=10
            )
            if result.returncode == 0:
                version = result.stdout.strip()
                self.result.add_pass(category, f"Docker Compose已安装: {version}")
            else:
                self.result.add_fail(category, "Docker Compose已安装")
        except Exception as e:
            self.result.add_fail(category, "Docker Compose已安装", f"未找到docker-compose命令: {e}")

        # 检查Docker服务是否运行
        try:
            result = subprocess.run(
                ["docker", "info"],
                capture_output=True,
                text=True,
                timeout=20
            )
            if result.returncode == 0:
                self.result.add_pass(category, "Docker服务运行中")
            else:
                self.result.add_fail(category, "Docker服务运行中", f"错误: {result.stderr}")
        except Exception as e:
            self.result.add_fail(category, "Docker服务运行中", f"无法连接Docker: {e}")

    def test_api_connectivity(self, host: str = "localhost", port: int = 8000, timeout: int = 60) -> bool:
        """测试API连接性"""
        print(f"\n{Colors.BOLD}🔌 测试API连接性{Colors.RESET}")
        print("-" * 50)

        category = "API测试"

        if not REQUESTS_AVAILABLE:
            self.result.add_warn(category, "requests库未安装", "pip install requests 以启用API测试")
            return False

        base_url = f"http://{host}:{port}"

        # 测试健康检查端点
        try:
            response = requests.get(f"{base_url}/health", timeout=5)
            if response.status_code == 200:
                data = response.json()
                if data.get("status") == "healthy":
                    self.result.add_pass(category, "健康检查端点正常")
                else:
                    self.result.add_fail(category, "健康检查端点", f"状态异常: {data}")
            else:
                self.result.add_fail(category, "健康检查端点", f"HTTP状态码: {response.status_code}")
        except requests.exceptions.ConnectionError:
            self.result.add_warn(category, "健康检查端点", "服务未启动或无法连接")
        except Exception as e:
            self.result.add_fail(category, "健康检查端点", f"异常: {e}")

        # 测试模型端点
        try:
            response = requests.get(f"{base_url}/models", timeout=5)
            if response.status_code == 200:
                self.result.add_pass(category, "模型列表端点正常")
            else:
                self.result.add_fail(category, "模型列表端点", f"HTTP状态码: {response.status_code}")
        except Exception as e:
            self.result.add_warn(category, "模型列表端点", f"无法访问: {e}")

        return True

    def test_prediction_endpoint(self, host: str = "localhost", port: int = 8000):
        """测试预测端点"""
        category = "API功能测试"

        if not REQUESTS_AVAILABLE:
            return

        base_url = f"http://{host}:{port}"
        test_data = {
            "employee_id": "TEST001",
            "course_id": "TEST_COURSE",
            "department": "IT",
            "prior_training_count": 2,
            "performance_score": 85.5,
            "training_hours": 40
        }

        try:
            response = requests.post(
                f"{base_url}/predict/training-success",
                json=test_data,
                timeout=10
            )
            if response.status_code == 200:
                result = response.json()
                if "prediction" in result or "will_complete" in result:
                    self.result.add_pass(category, "培训成功预测端点正常")
                else:
                    self.result.add_fail(category, "培训成功预测端点", "返回格式不正确")
            else:
                self.result.add_fail(category, "培训成功预测端点", f"HTTP状态码: {response.status_code}")
        except requests.exceptions.ConnectionError:
            self.result.add_warn(category, "培训成功预测端点", "服务未启动")
        except Exception as e:
            self.result.add_fail(category, "培训成功预测端点", f"异常: {e}")

    def validate_environment_configs(self):
        """验证环境配置文件"""
        print(f"\n{Colors.BOLD}⚙️  验证环境配置{Colors.RESET}")
        print("-" * 50)

        category = "环境配置"

        env_example = self.base_dir / "env" / ".env.example"
        if env_example.exists():
            with open(env_example, 'r', encoding='utf-8') as f:
                content = f.read()

            # 检查关键配置项
            required_vars = ["ENVIRONMENT", "PROJECT_NAME", "API_PORT"]
            for var in required_vars:
                if var in content:
                    self.result.add_pass(category, f"包含 {var} 配置")
                else:
                    self.result.add_warn(category, f"缺少 {var} 配置")

    def validate_script_compatibility(self):
        """验证脚本兼容性"""
        print(f"\n{Colors.BOLD}📜 验证脚本兼容性{Colors.RESET}")
        print("-" * 50)

        category = "脚本兼容性"

        # 检查Bash脚本
        bash_scripts = [
            "scripts/deploy.sh",
            "scripts/health_check.sh",
            "scripts/rollback.sh",
            "start.sh"
        ]

        for script in bash_scripts:
            script_path = self.base_dir / script
            if script_path.exists():
                with open(script_path, 'r', encoding='utf-8') as f:
                    shebang = f.readline().strip()
                    if shebang.startswith("#!/bin/bash") or shebang.startswith("#!/bin/sh"):
                        self.result.add_pass(category, f"{script} Shebang正确")
                    else:
                        self.result.add_warn(category, f"{script} Shebang", f"当前: {shebang}")

                    # 检查换行符（LF）
                    content = f.read()
                    if '\r\n' not in content:
                        self.result.add_pass(category, f"{script} 换行符格式(LF)")
                    else:
                        self.result.add_warn(category, f"{script} 包含Windows换行符")

    def generate_report(self, output_file: str = None):
        """生成验证报告"""
        print(f"\n{Colors.BOLD}📊 生成验证报告{Colors.RESET}")
        print("=" * 60)

        print(f"\n  {Colors.BOLD}验证结果统计:{Colors.RESET}")
        print(f"    {Colors.GREEN}✓ 通过: {self.result.passed}{Colors.RESET}")
        print(f"    {Colors.RED}✗ 失败: {self.result.failed}{Colors.RESET}")
        print(f"    {Colors.YELLOW}! 警告: {self.result.warnings}{Colors.RESET}")
        print(f"    总计: {self.result.passed + self.result.failed + self.result.warnings}")

        if output_file:
            report_path = self.base_dir / output_file
            report_data = {
                "timestamp": time.strftime("%Y-%m-%d %H:%M:%S"),
                "summary": {
                    "passed": self.result.passed,
                    "failed": self.result.failed,
                    "warnings": self.result.warnings
                },
                "results": self.result.results
            }

            with open(report_path, 'w', encoding='utf-8') as f:
                json.dump(report_data, f, indent=2, ensure_ascii=False)

            print(f"\n  详细报告: {report_path}")

        print(f"\n{Colors.BOLD}结论:{Colors.RESET}")
        if self.result.failed > 0:
            print(f"  {Colors.RED}❌ 发现失败项，请检查并修复问题{Colors.RESET}")
            return False
        elif self.result.warnings > 0:
            print(f"  {Colors.YELLOW}⚠️  验证通过，但有警告建议优化{Colors.RESET}")
            return True
        else:
            print(f"  {Colors.GREEN}✅ 所有验证通过！{Colors.RESET}")
            return True


def main():
    parser = argparse.ArgumentParser(description="ML模型平台验证工具")
    parser.add_argument("--check-config", action="store_true", help="仅检查配置文件")
    parser.add_argument("--test-api", action="store_true", help="仅测试API服务")
    parser.add_argument("--api-host", default="localhost", help="API主机地址")
    parser.add_argument("--api-port", type=int, default=8000, help="API端口")
    parser.add_argument("--report", default="validation_report.json", help="报告输出文件")
    parser.add_argument("--full", action="store_true", help="执行完整验证（包括Docker构建测试）")

    args = parser.parse_args()

    print(f"\n{Colors.CYAN}{'=' * 60}{Colors.RESET}")
    print(f"{Colors.CYAN}           ML模型平台 验证工具 v1.0{Colors.RESET}")
    print(f"{Colors.CYAN}{'=' * 60}{Colors.RESET}")

    validator = Validator()

    if args.test_api:
        validator.test_api_connectivity(args.api_host, args.api_port)
        validator.test_prediction_endpoint(args.api_host, args.api_port)
    elif args.check_config:
        validator.check_required_files()
        validator.validate_docker_compose()
        validator.validate_dockerfiles()
        validator.validate_environment_configs()
        validator.validate_script_compatibility()
        validator.check_docker_environment()
    else:
        validator.check_required_files()
        validator.validate_docker_compose()
        validator.validate_dockerfiles()
        validator.validate_environment_configs()
        validator.validate_script_compatibility()
        validator.check_docker_environment()
        validator.test_api_connectivity()
        validator.test_prediction_endpoint()

    success = validator.generate_report(args.report)
    print("\n" + "=" * 60 + "\n")
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
