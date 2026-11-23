"""Integración con medios de pago SIN dinero real.

- STRIPE_TEST con STRIPE_SECRET_KEY (sk_test_...): Stripe Checkout en modo prueba + webhook firmado.
- Pasarelas sin credenciales (STRIPE_TEST sin clave, PAYPAL_SANDBOX, MERCADOPAGO_TEST): "sandbox simulado":
  la API genera una referencia SIM-... y el cliente confirma con /pagos/{id}/simular usando
  tarjetas de prueba (mismo comportamiento que las tarjetas de prueba de Stripe).
- TRANSFERENCIA / QR / EFECTIVO: simulación controlada; el laboratorio confirma manualmente el comprobante.
"""
import hashlib
import hmac
import time
import uuid

import requests
from flask import current_app

from ..errors import ApiError

PASARELAS = ("STRIPE_TEST", "PAYPAL_SANDBOX", "MERCADOPAGO_TEST")
MANUALES = ("TRANSFERENCIA", "QR", "EFECTIVO")

# Tarjetas de prueba (números públicos de documentación de Stripe) -> resultado simulado
TARJETAS_PRUEBA = {
    "4242424242424242": ("APROBADO", None),
    "4000000000000002": ("RECHAZADO", "Tarjeta declinada (card_declined)"),
    "4000000000009995": ("RECHAZADO", "Fondos insuficientes (insufficient_funds)"),
    "4000000000000069": ("RECHAZADO", "Tarjeta expirada (expired_card)"),
}


def stripe_activo() -> bool:
    return current_app.config.get("STRIPE_SECRET_KEY", "").startswith("sk_test_")


def iniciar_checkout(pago: dict, metodo: str, descripcion: str) -> dict:
    """Crea la sesión de cobro. Devuelve {referencia, url, modo, instrucciones}."""
    base = current_app.config["PUBLIC_BASE_URL"].rstrip("/")
    if metodo == "STRIPE_TEST" and stripe_activo():
        r = requests.post("https://api.stripe.com/v1/checkout/sessions", timeout=15,
                          auth=(current_app.config["STRIPE_SECRET_KEY"], ""),
                          headers={"Idempotency-Key": f"pago-{pago['pago_id']}"},
                          data={"mode": "payment",
                                "line_items[0][price_data][currency]": "usd",
                                "line_items[0][price_data][unit_amount]": int(round(float(pago["monto"]) * 100)),
                                "line_items[0][price_data][product_data][name]": descripcion[:120],
                                "line_items[0][quantity]": 1,
                                "client_reference_id": str(pago["pago_id"]),
                                "metadata[pago_id]": str(pago["pago_id"]),
                                "metadata[codigo]": pago["codigo"],
                                "expires_at": int(time.time()) + 31 * 60,
                                "success_url": f"{base}/pago/exito?pago={pago['pago_id']}",
                                "cancel_url": f"{base}/pago/cancelado?pago={pago['pago_id']}"})
        if r.status_code >= 400:
            raise ApiError(502, f"Stripe rechazó la creación del cobro: {r.json().get('error', {}).get('message', r.text)[:200]}",
                           "PASARELA_ERROR")
        s = r.json()
        return {"referencia": s["id"], "url": s["url"], "modo": "STRIPE_TEST", "instrucciones": None}

    if metodo in PASARELAS:
        ref = f"SIM-{metodo.split('_')[0]}-{uuid.uuid4().hex[:16].upper()}"
        return {"referencia": ref, "url": f"{base}/api/pagos/{pago['pago_id']}/simular", "modo": "SANDBOX_SIMULADO",
                "instrucciones": "Confirme con POST /api/pagos/{id}/simular usando una tarjeta de prueba "
                                 "(4242424242424242 aprueba, 4000000000000002 rechaza)."}

    # Transferencia / QR / efectivo: datos ficticios para la simulación controlada
    instrucciones = {
        "TRANSFERENCIA": {"banco": "Banco de Pruebas (ficticio)", "cuenta": "0000000000", "tipo": "Ahorros",
                          "beneficiario": "Laboratorio Clínico (ficticio)", "referencia": pago["codigo"],
                          "monto": float(pago["monto"])},
        "QR": {"qr_payload": f"LABPAY|{pago['codigo']}|{float(pago['monto']):.2f}|USD", "referencia": pago["codigo"]},
        "EFECTIVO": {"mensaje": "Pague en ventanilla indicando el código", "referencia": pago["codigo"]},
    }[metodo]
    return {"referencia": None, "url": None, "modo": "MANUAL", "instrucciones": instrucciones}


def consultar_stripe(session_id: str) -> dict:
    r = requests.get(f"https://api.stripe.com/v1/checkout/sessions/{session_id}", timeout=15,
                     auth=(current_app.config["STRIPE_SECRET_KEY"], ""))
    if r.status_code >= 400:
        raise ApiError(502, "No se pudo consultar el estado en Stripe.", "PASARELA_ERROR")
    return r.json()


def verificar_firma_stripe(payload: bytes, cabecera: str, secreto: str, tolerancia: int = 300) -> None:
    """Verificación manual de la cabecera Stripe-Signature (t=...,v1=...)."""
    try:
        partes = dict(p.split("=", 1) for p in cabecera.split(","))
        ts = int(partes["t"])
        firmas = [v for k, v in (p.split("=", 1) for p in cabecera.split(",")) if k == "v1"]
    except Exception:  # noqa: BLE001
        raise ApiError(400, "Firma de webhook inválida.", "FIRMA_INVALIDA") from None
    esperado = hmac.new(secreto.encode(), f"{ts}.".encode() + payload, hashlib.sha256).hexdigest()
    if abs(time.time() - ts) > tolerancia or not any(hmac.compare_digest(esperado, f) for f in firmas):
        raise ApiError(400, "Firma de webhook inválida.", "FIRMA_INVALIDA")
