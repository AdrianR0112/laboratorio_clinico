"""Punto de entrada WSGI (gunicorn wsgi:app)."""
from werkzeug.middleware.proxy_fix import ProxyFix

from app import create_app

app = create_app()
# Detrás de Nginx / Azure Load Balancer: respetar X-Forwarded-For/Proto/Host
app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000, debug=False)
