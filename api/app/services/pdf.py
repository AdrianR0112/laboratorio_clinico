"""Generación del informe de resultados en PDF (reportlab)."""
import hashlib
import io
from datetime import datetime

from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib.units import cm
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle


def _v(x, defecto="—"):
    if x is None or x == "":
        return defecto
    if isinstance(x, float) or hasattr(x, "quantize"):
        return f"{float(x):g}"
    if hasattr(x, "strftime"):
        return x.strftime("%Y-%m-%d %H:%M")
    return str(x)


def informe_resultado(lab: dict, r: dict) -> tuple[bytes, str]:
    """Devuelve (bytes del PDF, sha256)."""
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=2 * cm, rightMargin=2 * cm, topMargin=1.6 * cm,
                            bottomMargin=1.6 * cm, title=f"Resultado {r.get('solicitud_codigo')}",
                            author=lab.get("nombre", "Laboratorio"))
    st = getSampleStyleSheet()
    chico = st["BodyText"].clone("chico", fontSize=8, leading=10)
    e = []

    e.append(Paragraph(f"<b>{lab.get('nombre', 'Laboratorio Clínico')}</b>", st["Title"]))
    e.append(Paragraph(f"{_v(lab.get('direccion'), '')} · Tel. {_v(lab.get('telefono'), '')} · "
                       f"{_v(lab.get('email'), '')}", chico))
    e.append(Spacer(1, 10))
    e.append(Paragraph("<b>INFORME DE RESULTADOS DE LABORATORIO</b>", st["Heading2"]))

    datos = [
        ["Paciente", _v(r.get("paciente")), "Cédula", _v(r.get("cedula"))],
        ["Solicitud", _v(r.get("solicitud_codigo")), "Muestra", _v(r.get("codigo_muestra"))],
        ["Examen", _v(r.get("examen")), "Categoría", _v(r.get("categoria"))],
        ["Toma de muestra", _v(r.get("fecha_toma_muestra")), "Validado", _v(r.get("fecha_validacion"))],
        ["Médico solicitante", _v(r.get("medico_solicitante")), "Estado / versión",
         f"{_v(r.get('estado'))} / v{_v(r.get('version'), '1')}"],
    ]
    t = Table(datos, colWidths=[3.2 * cm, 5.5 * cm, 3 * cm, 5.3 * cm])
    t.setStyle(TableStyle([("FONTSIZE", (0, 0), (-1, -1), 9), ("FONTNAME", (0, 0), (0, -1), "Helvetica-Bold"),
                           ("FONTNAME", (2, 0), (2, -1), "Helvetica-Bold"),
                           ("GRID", (0, 0), (-1, -1), 0.25, colors.grey),
                           ("BACKGROUND", (0, 0), (0, -1), colors.whitesmoke),
                           ("BACKGROUND", (2, 0), (2, -1), colors.whitesmoke)]))
    e += [t, Spacer(1, 14)]

    filas = [["Parámetro", "Resultado", "Unidad", "Valores de referencia", ""]]
    estilos = []
    for i, v in enumerate(r.get("valores", []), start=1):
        valor = _v(v.get("valor_numerico")) if v.get("valor_numerico") is not None else _v(v.get("valor_texto"))
        if v.get("valor_min") is not None or v.get("valor_max") is not None:
            ref = f"{_v(v.get('valor_min'), '')} – {_v(v.get('valor_max'), '')}".strip(" –")
        else:
            ref = _v(v.get("referencia_texto"))
        alerta = "▲▼ Fuera de rango" if v.get("fuera_rango") else ""
        filas.append([_v(v.get("parametro")), valor, _v(v.get("unidad"), ""), ref, alerta])
        if v.get("fuera_rango"):
            estilos += [("TEXTCOLOR", (1, i), (1, i), colors.red), ("FONTNAME", (1, i), (1, i), "Helvetica-Bold"),
                        ("TEXTCOLOR", (4, i), (4, i), colors.red)]
    tv = Table(filas, colWidths=[5 * cm, 2.8 * cm, 2.2 * cm, 4 * cm, 3 * cm], repeatRows=1)
    tv.setStyle(TableStyle([("FONTSIZE", (0, 0), (-1, -1), 9),
                            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#1f4e79")),
                            ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
                            ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
                            ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#f3f6fa")]),
                            ("LINEBELOW", (0, 0), (-1, -1), 0.25, colors.lightgrey)] + estilos))
    e += [tv, Spacer(1, 12)]

    if r.get("conclusion"):
        e += [Paragraph("<b>Conclusión del laboratorio</b>", st["Heading4"]), Paragraph(_v(r["conclusion"]), st["BodyText"])]
    obs = r.get("observaciones") or []
    if obs:
        e.append(Paragraph("<b>Observaciones del médico tratante</b>", st["Heading4"]))
        for o in obs:
            e.append(Paragraph(f"{_v(o.get('fecha') or o.get('created_at'))} — <i>{_v(o.get('medico'))}</i>: "
                               f"{_v(o.get('observacion'))}", st["BodyText"]))
    e += [Spacer(1, 18), Paragraph(f"Analizado por: {_v(r.get('laboratorista'))} · Validado por: "
                                   f"{_v(r.get('validado_por'), _v(r.get('laboratorista')))}", chico),
          Paragraph(f"Documento generado el {datetime.utcnow():%Y-%m-%d %H:%M} UTC. Datos sintéticos con fines académicos.",
                    chico)]
    doc.build(e)
    contenido = buf.getvalue()
    return contenido, hashlib.sha256(contenido).hexdigest()


def informe_tabla(lab: dict, titulo: str, subtitulo: str, columnas: list[tuple[str, str]], filas: list[dict],
                  totales: dict | None = None, generado_por: str | None = None) -> bytes:
    """Reporte tabular genérico (A4 horizontal) con encabezado del laboratorio y fila de totales."""
    from reportlab.lib.pagesizes import landscape

    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=landscape(A4), leftMargin=1.5 * cm, rightMargin=1.5 * cm,
                            topMargin=1.4 * cm, bottomMargin=1.4 * cm, title=titulo,
                            author=lab.get("nombre", "Laboratorio"))
    st = getSampleStyleSheet()
    chico = st["BodyText"].clone("chico", fontSize=8, leading=10)
    celda = st["BodyText"].clone("celda", fontSize=8, leading=9.5)
    enc = celda.clone("enc", textColor=colors.white)
    e = [Paragraph(f"<b>{lab.get('nombre', 'Laboratorio Clínico')}</b>", st["Title"]),
         Paragraph(f"{_v(lab.get('direccion'), '')} · Tel. {_v(lab.get('telefono'), '')} · {_v(lab.get('email'), '')}",
                   chico),
         Spacer(1, 8), Paragraph(f"<b>{titulo.upper()}</b>", st["Heading2"]), Paragraph(subtitulo, st["BodyText"]),
         Spacer(1, 8)]

    datos = [[Paragraph(f"<b>{t}</b>", enc) for _, t in columnas]]
    for f in filas:
        datos.append([Paragraph(_v(f.get(c), ""), celda) for c, _ in columnas])
    if totales:
        datos.append([Paragraph("<b>TOTAL</b>", celda) if i == 0 else Paragraph(f"<b>{_v(totales.get(c), '')}</b>", celda)
                      for i, (c, _) in enumerate(columnas)])
    if not filas:
        datos.append([Paragraph("Sin registros en el periodo.", celda)] + [""] * (len(columnas) - 1))
    ancho = (landscape(A4)[0] - 3 * cm) / len(columnas)
    t = Table(datos, colWidths=[ancho] * len(columnas), repeatRows=1)
    estilo = [("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#1f4e79")),
              ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
              ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#f3f6fa")]),
              ("LINEBELOW", (0, 0), (-1, -1), 0.25, colors.lightgrey), ("VALIGN", (0, 0), (-1, -1), "TOP")]
    if totales:
        estilo.append(("BACKGROUND", (0, -1), (-1, -1), colors.HexColor("#dde7f2")))
    t.setStyle(TableStyle(estilo))
    e += [t, Spacer(1, 12),
          Paragraph(f"{len(filas)} registros · Generado por {_v(generado_por, 'sistema')} el "
                    f"{datetime.utcnow():%Y-%m-%d %H:%M} UTC. Datos sintéticos con fines académicos.", chico)]
    doc.build(e)
    return buf.getvalue()
