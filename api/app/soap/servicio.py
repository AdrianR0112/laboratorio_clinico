"""Servicio SOAP 1.1 (document/literal) para interoperabilidad con sistemas externos.

GET  /soap/laboratorio?wsdl  -> contrato WSDL
POST /soap/laboratorio       -> sobre SOAP (XML). Autenticación: cabecera HTTP X-API-Key.
"""
import hmac
import logging
from datetime import date
from pathlib import Path

from flask import Blueprint, Response, current_app, g, request
from lxml import etree

from ..db import azure, contingencia
from ..errors import ApiError, AzureNoDisponible

log = logging.getLogger("api.soap")
bp = Blueprint("soap", __name__, url_prefix="/soap")

SOAP_NS = "http://schemas.xmlsoap.org/soap/envelope/"
TNS = "http://laboratorio.clinico/soap"
_WSDL = (Path(__file__).parent / "laboratorio.wsdl").read_text(encoding="utf-8")
_PARSER = etree.XMLParser(resolve_entities=False, no_network=True, huge_tree=False, remove_blank_text=True)


def _endpoint() -> str:
    return current_app.config["PUBLIC_BASE_URL"].rstrip("/") + "/soap/laboratorio"


def _xml(elemento) -> Response:
    return Response(etree.tostring(elemento, xml_declaration=True, encoding="UTF-8"),
                    mimetype="text/xml; charset=utf-8")


def _sobre(cuerpo) -> etree._Element:
    env = etree.Element(f"{{{SOAP_NS}}}Envelope", nsmap={"soap": SOAP_NS, "tns": TNS})
    body = etree.SubElement(env, f"{{{SOAP_NS}}}Body")
    body.append(cuerpo)
    return env


def _fault(codigo: str, mensaje: str, status: int = 500) -> Response:
    f = etree.Element(f"{{{SOAP_NS}}}Fault")
    etree.SubElement(f, "faultcode").text = f"soap:{codigo}"
    etree.SubElement(f, "faultstring").text = mensaje
    resp = _xml(_sobre(f))
    resp.status_code = status
    return resp


def _el(padre, nombre: str, valor=None):
    e = etree.SubElement(padre, f"{{{TNS}}}{nombre}")
    if valor is not None:
        e.text = valor if isinstance(valor, str) else (str(valor).lower() if isinstance(valor, bool) else str(valor))
    return e


def _texto(req, nombre: str) -> str:
    e = req.find(f"{{{TNS}}}{nombre}")
    if e is None or not (e.text or "").strip():
        raise ApiError(400, f"Falta el elemento '{nombre}'.", "Client")
    return e.text.strip()


def _num(v) -> str:
    return "" if v is None else f"{float(v):g}"


# --------------------------------------------------------------------------- operaciones
def consultar_resultados(req):
    cedula = _texto(req, "cedula")
    if not cedula.isdigit() or len(cedula) not in (10, 13):
        raise ApiError(400, "Cédula inválida.", "Client")
    resp = etree.Element(f"{{{TNS}}}ConsultarResultadosResponse")
    _el(resp, "cedula", cedula)
    try:
        filas = azure.consulta("SELECT resultado_id, solicitud_codigo, examen, estado_resultado, fecha_validacion, "
                               "conclusion, parametro, valor_numerico, valor_texto, unidad, valor_min, valor_max, "
                               "referencia_texto, fuera_rango FROM laboratorio.vw_resultados_paciente "
                               "WHERE cedula = ? ORDER BY resultado_id, parametro", cedula)
        _el(resp, "origenDatos", "AZURE_SQL")
        agrupado: dict[int, dict] = {}
        for f in filas:
            r = agrupado.setdefault(f["resultado_id"], {**f, "valores": []})
            r["valores"].append(f)
        resultados = list(agrupado.values())
    except AzureNoDisponible:
        g.origen_datos = "supabase"
        _el(resp, "origenDatos", "SUPABASE_CONTINGENCIA")
        resultados = [{"resultado_id": r["resultado_id"], "solicitud_codigo": r["solicitud_codigo"],
                       "examen": r["examen_nombre"], "estado_resultado": r["estado"],
                       "fecha_validacion": r["fecha_resultado"], "conclusion": r["conclusion"], "valores": r["valores"]}
                      for r in contingencia.resultados_por_cedula(cedula)]
    for r in resultados:
        e = _el(resp, "resultado")
        _el(e, "resultadoId", r["resultado_id"])
        _el(e, "solicitud", r["solicitud_codigo"])
        _el(e, "examen", r["examen"])
        _el(e, "estado", r["estado_resultado"])
        if r.get("fecha_validacion"):
            _el(e, "fechaValidacion", str(r["fecha_validacion"]))
        if r.get("conclusion"):
            _el(e, "conclusion", r["conclusion"])
        vs = _el(e, "valores")
        for v in r["valores"]:
            ve = _el(vs, "valor")
            _el(ve, "parametro", v["parametro"])
            _el(ve, "valor", _num(v["valor_numerico"]) if v.get("valor_numerico") is not None else (v.get("valor_texto") or ""))
            if v.get("unidad"):
                _el(ve, "unidad", v["unidad"])
            ref = (f"{_num(v.get('valor_min'))} - {_num(v.get('valor_max'))}".strip(" -")
                   if v.get("valor_min") is not None or v.get("valor_max") is not None else v.get("referencia_texto"))
            if ref:
                _el(ve, "referencia", ref)
            _el(ve, "fueraRango", bool(v.get("fuera_rango")))
    return resp


def consultar_estado_solicitud(req):
    codigo = _texto(req, "codigo")
    s = azure.uno("SELECT codigo, estado, paciente, total, total_examenes, examenes_completados, ultimo_estado_pago "
                  "FROM laboratorio.vw_solicitudes_resumen WHERE codigo = ?", codigo)
    if not s:
        raise ApiError(404, f"La solicitud {codigo} no existe.", "Client")
    resp = etree.Element(f"{{{TNS}}}ConsultarEstadoSolicitudResponse")
    _el(resp, "codigo", s["codigo"])
    _el(resp, "estado", s["estado"])
    _el(resp, "paciente", s["paciente"])
    _el(resp, "total", f"{s['total']:.2f}")
    _el(resp, "totalExamenes", s["total_examenes"])
    _el(resp, "examenesCompletados", s["examenes_completados"])
    if s["ultimo_estado_pago"]:
        _el(resp, "estadoPago", s["ultimo_estado_pago"])
    return resp


def consultar_disponibilidad(req):
    try:
        fecha = date.fromisoformat(_texto(req, "fecha"))
    except ValueError:
        raise ApiError(400, "Fecha inválida (AAAA-MM-DD).", "Client") from None
    filas = azure.consulta("SELECT franja_id, hora_inicio, hora_fin, cupos_libres FROM agenda.vw_franjas_disponibles "
                           "WHERE fecha = ? ORDER BY hora_inicio", fecha)
    resp = etree.Element(f"{{{TNS}}}ConsultarDisponibilidadResponse")
    _el(resp, "fecha", fecha.isoformat())
    for f in filas:
        e = _el(resp, "franja")
        _el(e, "franjaId", f["franja_id"])
        _el(e, "horaInicio", f["hora_inicio"].strftime("%H:%M"))
        _el(e, "horaFin", f["hora_fin"].strftime("%H:%M"))
        _el(e, "cuposLibres", f["cupos_libres"])
    return resp


OPERACIONES = {"ConsultarResultados": consultar_resultados,
               "ConsultarEstadoSolicitud": consultar_estado_solicitud,
               "ConsultarDisponibilidad": consultar_disponibilidad}


@bp.route("/laboratorio", methods=["GET"])
def wsdl():
    if "wsdl" not in {k.lower() for k in request.args}:
        return Response("Servicio SOAP del Laboratorio. Contrato: ?wsdl", mimetype="text/plain")
    return Response(_WSDL.replace("{{ENDPOINT}}", _endpoint()), mimetype="text/xml; charset=utf-8")


@bp.route("/laboratorio", methods=["POST"])
def invocar():
    clave = current_app.config.get("SOAP_API_KEY", "")
    if not clave or not hmac.compare_digest(request.headers.get("X-API-Key", ""), clave):
        return _fault("Client", "No autorizado: cabecera X-API-Key inválida.", 401)
    try:
        sobre = etree.fromstring(request.get_data(), _PARSER)
        body = sobre.find(f"{{{SOAP_NS}}}Body")
        if body is None or len(body) == 0:
            return _fault("Client", "Sobre SOAP sin Body.", 400)
        req = body[0]
        nombre = etree.QName(req).localname
        if etree.QName(req).namespace != TNS or nombre not in OPERACIONES:
            return _fault("Client", f"Operación no soportada: {nombre}", 400)
        return _xml(_sobre(OPERACIONES[nombre](req)))
    except etree.XMLSyntaxError:
        return _fault("Client", "XML mal formado.", 400)
    except ApiError as e:
        return _fault("Client" if e.status < 500 else "Server", e.mensaje, e.status if e.status != 404 else 500)
    except Exception as e:  # noqa: BLE001
        log.error("Error SOAP: %s", e, exc_info=True)
        return _fault("Server", "Error interno del servicio.", 500)
