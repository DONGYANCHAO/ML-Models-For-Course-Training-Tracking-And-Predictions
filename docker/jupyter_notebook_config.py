import os
from IPython.lib import passwd

# Jupyter配置
c.NotebookApp.ip = '0.0.0.0'
c.NotebookApp.port = 8888
c.NotebookApp.open_browser = False
c.NotebookApp.allow_root = True
c.NotebookApp.notebook_dir = '/app'

# 启用密码认证（可选）
# c.NotebookApp.password = passwd('your_password')
# c.NotebookApp.token = ''

# 自动重载
c.NotebookApp.autoreload = True

# 禁用检查更新
c.NotebookApp.disable_check_xsrf = True

# 扩展配置
c.NotebookApp.nbserver_extensions = {
    'jupyter_nbextensions_configurator': True,
}

# 内核配置
c.KernelSpecManager.ensure_native_kernel = True
