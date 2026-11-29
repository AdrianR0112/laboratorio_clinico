"""Medios de pago (sin dinero real).

- PAYPAL_SANDBOX: PayPal Orders API v2 en modo sandbox. La API crea la orden, el paciente la aprueba en
  sandbox.paypal.com con su cuenta comprador de pruebas y la API la **captura del lado del servidor** al volver
  (return_url), al consultar el estado (polling) o por webhook firmado (solo con dominio público).
- TRANSFERENCIA / QR: el paciente transfiere a la cuenta del laboratorio y reporta su comprobante; el laboratorio
  lo verifica y confirma (sistema transaccional).
- EFECTIVO: solo en ventanilla, registrado por el personal.
"""
import io
import threading
import time
from decimal import Decimal

import requests
import segno
from flask import current_app

from ..errors import ApiError

PASARELAS = ("PAYPAL_SANDBOX",)
MANUALES = ("TRANSFERENCIA", "QR", "EFECTIVO")
DEL_PACIENTE = ("PAYPAL_SANDBOX", "TRANSFERENCIA", "QR")   # el efectivo solo se registra en ventanilla

_token = {"valor": None, "vence": 0.0}
_token_lock = threading.Lock()


# --------------------------------------------------------------------------- PayPal
def paypal_configurado() -> bool:
    c = current_app.config
    return bool(c.get("PAYPAL_CLIENT_ID") and c.get("PAYPAL_CLIENT_SECRET"))


def _base() -> str:
    return current_app.config["PAYPAL_API_BASE"]


def paypal_token() -> str:
    """Token OAuth (client_credentials) reutilizado hasta 60 s antes de su vencimiento."""
    if not paypal_configurado():
        raise ApiError(503, "PayPal no está configurado en el servidor.", "PASARELA_NO_CONFIGURADA")
    with _token_lock:
        if _token["valor"] and time.time() < _token["vence"]:
            return _token["valor"]
        r = requests.post(f"{_base()}/v1/oauth2/token", timeout=15, data={"grant_type": "client_credentials"},
                          auth=(current_app.config["PAYPAL_CLIENT_ID"], current_app.config["PAYPAL_CLIENT_SECRET"]))
        if r.status_code >= 400:
            raise ApiError(502, "No se pudo autenticar con PayPal.", "PASARELA_ERROR")
        d = r.json()
        _token.update(valor=d["access_token"], vence=time.time() + int(d.get("expires_in", 300)) - 60)
        return _token["valor"]


def _paypal(metodo: str, ruta: str, cuerpo: dict | None = None, request_id: str | None = None) -> requests.Response:
    h = {"Authorization": f"Bearer {paypal_token()}", "Content-Type": "application/json",
         "Prefer": "return=representation"}
    if request_id:
        h["PayPal-Request-Id"] = request_id          # idempotencia del lado de PayPal
    try:
        return requests.request(metodo, f"{_base()}{ruta}", json=cuerpo, headers=h, timeout=20)
    except requests.RequestException as e:
        raise ApiError(502, f"PayPal no respondió: {type(e).__name__}", "PASARELA_ERROR") from None


def _error_paypal(r: requests.Response) -> str:
    try:
        d = r.json()
        det = (d.get("details") or [{}])[0]
        return det.get("issue") or d.get("name") or str(r.status_code)
    except ValueError:
        return str(r.status_code)


def crear_orden_paypal(pago: dict, descripcion: str) -> dict:
    """Crea la orden (intent CAPTURE). Devuelve {referencia, url, modo, instrucciones}."""
    base = current_app.config["PUBLIC_BASE_URL"].rstrip("/")
    cuerpo = {
        "intent": "CAPTURE",
        "purchase_units": [{
            "reference_id": pago["codigo"],
            "custom_id": str(pago["pago_id"]),
            "invoice_id": pago["codigo"],
            "description": descripcion[:127],
            "amount": {"currency_code": pago.get("moneda") or "USD", "value": f"{Decimal(str(pago['monto'])):.2f}"},
        }],
        "payment_source": {"paypal": {"experience_context": {
            "brand_name": "Laboratorio Clínico BioAndes",
            "locale": "es-EC",
            "shipping_preference": "NO_SHIPPING",
            "user_action": "PAY_NOW",
            "return_url": f"{base}/api/pagos/paypal/retorno",
            "cancel_url": f"{base}/api/pagos/paypal/cancelado",
        }}},
    }
    r = _paypal("POST", "/v2/checkout/orders", cuerpo, request_id=f"orden-{pago['codigo']}")
    if r.status_code >= 400:
        raise ApiError(502, f"PayPal rechazó la creación de la orden ({_error_paypal(r)}).", "PASARELA_ERROR")
    o = r.json()
    url = next((l["href"] for l in o.get("links", []) if l.get("rel") in ("payer-action", "approve")), None)
    return {"referencia": o["id"], "url": url, "modo": "PAYPAL_SANDBOX", "instrucciones": None}


def consultar_orden_paypal(order_id: str) -> dict:
    r = _paypal("GET", f"/v2/checkout/orders/{order_id}")
    if r.status_code >= 400:
        raise ApiError(502, f"No se pudo consultar la orden en PayPal ({_error_paypal(r)}).", "PASARELA_ERROR")
    return r.json()


def capturar_orden_paypal(order_id: str, pago: dict) -> tuple[str, str | None, str | None, dict]:
    """Captura una orden aprobada. Devuelve (estado, motivo, id_captura, payload para la trazabilidad).

    estado: APROBADO | RECHAZADO | PENDIENTE (aún no aprobada por el comprador o captura pendiente).
    """
    r = _paypal("POST", f"/v2/checkout/orders/{order_id}/capture", {}, request_id=f"captura-{pago['codigo']}")
    if r.status_code == 422:
        issue = _error_paypal(r)
        if issue == "ORDER_ALREADY_CAPTURED":
            o = consultar_orden_paypal(order_id)
        elif issue in ("ORDER_NOT_APPROVED", "PAYER_ACTION_REQUIRED"):
            return "PENDIENTE", None, None, {"issue": issue}
        else:   # INSTRUMENT_DECLINED, PAYER_CANNOT_PAY, etc.
            return "RECHAZADO", f"PayPal rechazó el pago ({issue})", None, {"issue": issue, "orden": order_id}
    elif r.status_code >= 400:
        raise ApiError(502, f"PayPal no pudo capturar el pago ({_error_paypal(r)}).", "PASARELA_ERROR")
    else:
        o = r.json()
    return _resultado_orden(o, pago)


def _resultado_orden(o: dict, pago: dict) -> tuple[str, str | None, str | None, dict]:
    unidad = (o.get("purchase_units") or [{}])[0]
    captura = ((unidad.get("payments") or {}).get("captures") or [{}])[0]
    payload = {"orden": o.get("id"), "estado_orden": o.get("status"), "captura": captura.get("id"),
               "estado_captura": captura.get("status"),
               "pagador": (o.get("payer") or {}).get("payer_id")}
    if o.get("status") == "COMPLETED" and captura.get("status") == "COMPLETED":
        monto = captura.get("amount") or {}
        if monto.get("currency_code") != (pago.get("moneda") or "USD") or \
                Decimal(monto.get("value", "0")) != Decimal(str(pago["monto"])).quantize(Decimal("0.01")):
            return "RECHAZADO", "El monto capturado en PayPal no coincide con el pago", captura.get("id"), payload
        return "APROBADO", None, captura.get("id"), payload
    if captura.get("status") in ("DECLINED", "FAILED"):
        return "RECHAZADO", f"PayPal rechazó la captura ({captura.get('status')})", captura.get("id"), payload
    return "PENDIENTE", None, captura.get("id"), payload


def estado_orden_paypal(order_id: str, pago: dict) -> tuple[str, str | None, str | None, dict]:
    """Polling: si el comprador aprobó pero no volvió al sitio, captura; si ya se capturó, informa el resultado."""
    o = consultar_orden_paypal(order_id)
    if o.get("status") == "APPROVED":
        return capturar_orden_paypal(order_id, pago)
    if o.get("status") == "COMPLETED":
        return _resultado_orden(o, pago)
    return "PENDIENTE", None, None, {"estado_orden": o.get("status")}


def verificar_webhook_paypal(cabeceras, evento: dict) -> bool:
    cuerpo = {"auth_algo": cabeceras.get("PAYPAL-AUTH-ALGO"), "cert_url": cabeceras.get("PAYPAL-CERT-URL"),
              "transmission_id": cabeceras.get("PAYPAL-TRANSMISSION-ID"),
              "transmission_sig": cabeceras.get("PAYPAL-TRANSMISSION-SIG"),
              "transmission_time": cabeceras.get("PAYPAL-TRANSMISSION-TIME"),
              "webhook_id": current_app.config["PAYPAL_WEBHOOK_ID"], "webhook_event": evento}
    r = _paypal("POST", "/v1/notifications/verify-webhook-signature", cuerpo)
    return r.status_code == 200 and r.json().get("verification_status") == "SUCCESS"


# --------------------------------------------------------------------------- transferencia / QR / efectivo
def payload_qr(pago: dict) -> str:
    b = current_app.config["BANCO"]
    return f"LABPAY|{pago['codigo']}|{Decimal(str(pago['monto'])):.2f}|{pago.get('moneda') or 'USD'}|{b['cuenta']}"


def qr_png(pago: dict) -> bytes:
    buf = io.BytesIO()
    segno.make(payload_qr(pago), error="m").save(buf, kind="png", scale=8, border=2)
    return buf.getvalue()


def instrucciones_manuales(pago: dict, metodo: str) -> dict:
    b = current_app.config["BANCO"]
    monto = float(pago["monto"])
    if metodo == "TRANSFERENCIA":
        datos = {**b, "monto": monto, "referencia": pago["codigo"],
                 "mensaje": "Transfiera el monto exacto indicando el código del pago y luego reporte su comprobante."}
    elif metodo == "QR":
        datos = {"qr_payload": payload_qr(pago), "qr_url": f"/api/pagos/{pago['pago_id']}/qr", "monto": monto,
                 "referencia": pago["codigo"], "banco": b["banco"], "titular": b["titular"],
                 "mensaje": "Escanee el código con la app de su banco y luego reporte el comprobante."}
    else:
        datos = {"mensaje": "Pago en ventanilla indicando el código", "referencia": pago["codigo"], "monto": monto}
    return {"referencia": None, "url": None, "modo": "MANUAL", "instrucciones": datos}
