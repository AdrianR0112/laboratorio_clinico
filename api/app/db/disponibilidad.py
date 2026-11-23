"""Circuit breaker de la base principal.

Si Azure SQL falla (tras los reintentos), la instancia pasa a modo CONTINGENCIA durante
CIRCUITO_ABIERTO_SEG segundos: las lecturas permitidas se sirven desde Supabase y las
escrituras responden 503. Pasado ese tiempo se deja pasar una petición de prueba
(semiabierto); si funciona se vuelve a modo AZURE y se registra la recuperación.
"""
import logging
import threading
import time
from datetime import datetime, timezone

log = logging.getLogger("api.disponibilidad")


class CircuitBreaker:
    def __init__(self, segundos_abierto: int = 30):
        self.segundos_abierto = segundos_abierto
        self._lock = threading.Lock()
        self._abierto_hasta = 0.0
        self._caido_desde: datetime | None = None
        self._ultimo_error: str | None = None
        self.eventos: list[dict] = []          # últimos cambios de estado (para /health/ready)

    def abierto(self) -> bool:
        return time.monotonic() < self._abierto_hasta

    @property
    def modo(self) -> str:
        return "CONTINGENCIA" if self._caido_desde else "AZURE"

    def fallo(self, error: str) -> None:
        with self._lock:
            self._abierto_hasta = time.monotonic() + self.segundos_abierto
            self._ultimo_error = error[:300]
            if self._caido_desde is None:
                self._caido_desde = datetime.now(timezone.utc)
                self._evento("FAILOVER_SUPABASE", f"Azure SQL no disponible: {self._ultimo_error}")
                log.warning("FAILOVER: Azure SQL no disponible -> modo contingencia (%s)", self._ultimo_error)

    def exito(self) -> datetime | None:
        """Marca éxito. Devuelve la fecha de caída si se acaba de recuperar (para registrarlo)."""
        if self._caido_desde is None:
            return None
        with self._lock:
            caido = self._caido_desde
            if caido is None:
                return None
            self._caido_desde = None
            self._abierto_hasta = 0.0
            seg = (datetime.now(timezone.utc) - caido).total_seconds()
            self._evento("RECUPERACION_AZURE", f"Azure SQL recuperado tras {seg:.1f} s")
            log.warning("RECUPERACION: Azure SQL disponible nuevamente tras %.1f s", seg)
            return caido

    def estado(self) -> dict:
        return {"modo": self.modo, "circuito_abierto": self.abierto(),
                "caido_desde": self._caido_desde.isoformat() if self._caido_desde else None,
                "ultimo_error": self._ultimo_error, "eventos": self.eventos[-10:]}

    def _evento(self, tipo: str, mensaje: str) -> None:
        self.eventos.append({"tipo": tipo, "mensaje": mensaje, "fecha": datetime.now(timezone.utc).isoformat()})
        self.eventos = self.eventos[-50:]


breaker = CircuitBreaker()
