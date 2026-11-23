import os

bind = "0.0.0.0:8000"
workers = int(os.getenv("GUNICORN_WORKERS", "2"))
worker_class = "gthread"
threads = int(os.getenv("GUNICORN_THREADS", "8"))
timeout = 60
graceful_timeout = 20
keepalive = 5
accesslog = None          # el acceso se registra en JSON desde la app
errorlog = "-"
loglevel = "info"
forwarded_allow_ips = "*"
