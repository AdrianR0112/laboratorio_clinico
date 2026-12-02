"""Esquemas marshmallow: validación de entrada y documentación OpenAPI."""
import re
from datetime import date

from flask import current_app
from marshmallow import Schema, ValidationError, fields, validate, validates, validates_schema

METODOS_PAGO = ("PAYPAL_SANDBOX", "TRANSFERENCIA", "QR", "EFECTIVO")
VIAS = ("ORAL", "INTRAVENOSA", "INTRAMUSCULAR", "SUBCUTANEA", "TOPICA", "INHALATORIA", "OTRA")

_texto = lambda maximo, **kw: fields.String(validate=validate.Length(min=1, max=maximo), **kw)  # noqa: E731


def cedula_valida(valor: str) -> bool:
    """Cédula ecuatoriana: 10 dígitos (13 para RUC). El dígito verificador (módulo 10) se valida
    solo si VALIDAR_DIGITO_CEDULA=true (los datos de prueba son sintéticos)."""
    if not re.fullmatch(r"\d{10}|\d{13}", valor or ""):
        return False
    if not current_app.config.get("VALIDAR_DIGITO_CEDULA"):
        return True
    provincia, tercero = int(valor[:2]), int(valor[2])
    if not (1 <= provincia <= 24 or provincia == 30) or tercero >= 6:
        return False
    coef = [2, 1, 2, 1, 2, 1, 2, 1, 2]
    suma = sum((d - 9 if d > 9 else d) for d in (int(valor[i]) * coef[i] for i in range(9)))
    return (10 - suma % 10) % 10 == int(valor[9])


class Cedula(fields.String):
    def _deserialize(self, value, attr, data, **kwargs):
        v = super()._deserialize(value, attr, data, **kwargs).strip()
        if not cedula_valida(v):
            raise ValidationError("Cédula inválida (10 dígitos numéricos).")
        return v


def password_segura(v: str):
    if (len(v) < 8 or len(v) > 128 or not re.search(r"[A-Z]", v) or not re.search(r"[a-z]", v)
            or not re.search(r"\d", v)):
        raise ValidationError("La contraseña debe tener 8-128 caracteres, mayúsculas, minúsculas y números.")


class PaginacionQuery(Schema):
    page = fields.Integer(load_default=1, validate=validate.Range(min=1))
    size = fields.Integer(load_default=20, validate=validate.Range(min=1, max=100))


class Busqueda(fields.String):
    """Texto de búsqueda: letras (con tildes), números, espacios y ' . -; máximo 60.
    Excluye los comodines de LIKE (% y _) y cualquier otro símbolo. Vacío → None."""
    _PATRON = re.compile(r"(?:[^\W_]|[ '’.-])*")

    def _deserialize(self, value, attr, data, **kwargs):
        v = super()._deserialize(value, attr, data, **kwargs).strip()
        if len(v) > 60:
            raise ValidationError("Máximo 60 caracteres.")
        if not self._PATRON.fullmatch(v):
            raise ValidationError("Use solo letras, números, espacios, apóstrofes, puntos o guiones.")
        return v or None


class PacientesQuery(PaginacionQuery):
    buscar = Busqueda(load_default=None)
    sexo = fields.String(load_default=None, validate=validate.OneOf(["M", "F", "O"]))
    tipo_sangre = fields.String(load_default=None, validate=validate.OneOf(["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"]))
    edad = fields.String(load_default=None, validate=validate.OneOf(["MENOR", "ADULTO", "MAYOR"]))
    orden = fields.String(load_default="APELLIDO", validate=validate.OneOf(["APELLIDO", "RECIENTES"]))


class TrabajoQuery(PaginacionQuery):
    buscar = Busqueda(load_default=None)
    etapa = fields.String(load_default=None, validate=validate.OneOf(["MUESTRA", "RESULTADO"]))
    categoria_id = fields.Integer(load_default=None, validate=validate.Range(min=1))


# --------------------------------------------------------------------------- auth / usuarios
class LoginSchema(Schema):
    email = fields.Email(required=True)
    password = fields.String(required=True, validate=validate.Length(min=1, max=128), load_only=True)


class RefreshSchema(Schema):
    pass


class PasswordSchema(Schema):
    actual = fields.String(required=True, load_only=True)
    nueva = fields.String(required=True, load_only=True, validate=password_segura)


class RegistroSchema(Schema):
    email = fields.Email(required=True, validate=validate.Length(max=150))
    password = fields.String(required=True, load_only=True, validate=password_segura)
    cedula = Cedula(required=True)
    nombres = _texto(100, required=True)
    apellidos = _texto(100, required=True)
    fecha_nacimiento = fields.Date(required=True)
    sexo = fields.String(required=True, validate=validate.OneOf(["M", "F", "O"]))
    telefono = fields.String(load_default=None, validate=validate.Regexp(r"^0\d{8,9}$", error="Teléfono inválido."))
    direccion = fields.String(load_default=None, validate=validate.Length(max=250))
    tipo_sangre = fields.String(load_default=None, validate=validate.OneOf(["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"]))
    alergias = fields.String(load_default=None, validate=validate.Length(max=500))
    contacto_emergencia = fields.String(load_default=None, validate=validate.Length(max=150))

    @validates("fecha_nacimiento")
    def _fnac(self, v, **_):
        if v > date.today() or v.year < 1900:
            raise ValidationError("Fecha de nacimiento fuera de rango.")


class PersonalSchema(Schema):
    rol = fields.String(required=True, validate=validate.OneOf(["MEDICO", "LABORATORISTA", "ADMIN"]))
    email = fields.Email(required=True, validate=validate.Length(max=150))
    password = fields.String(required=True, load_only=True, validate=password_segura)
    cedula = Cedula(required=True)
    nombres = _texto(100, required=True)
    apellidos = _texto(100, required=True)
    telefono = fields.String(load_default=None, validate=validate.Regexp(r"^0\d{8,9}$"))
    especialidad_id = fields.Integer(load_default=None, validate=validate.Range(min=1))
    registro_profesional = fields.String(load_default=None, validate=validate.Length(min=3, max=30))
    area = fields.String(load_default=None, validate=validate.Length(max=80))

    @validates_schema
    def _por_rol(self, d, **_):
        if d["rol"] == "MEDICO" and (not d.get("especialidad_id") or not d.get("registro_profesional")):
            raise ValidationError("El médico requiere especialidad_id y registro_profesional.")
        if d["rol"] == "LABORATORISTA" and not d.get("registro_profesional"):
            raise ValidationError("El laboratorista requiere registro_profesional.")


class RolesSchema(Schema):
    agregar = fields.List(fields.String(validate=validate.OneOf(["PACIENTE", "LABORATORISTA", "MEDICO", "ADMIN"])), load_default=list)
    quitar = fields.List(fields.String(validate=validate.OneOf(["PACIENTE", "LABORATORISTA", "MEDICO", "ADMIN"])), load_default=list)


class EstadoUsuarioSchema(Schema):
    activo = fields.Boolean(required=True)


class UsuariosQuery(PaginacionQuery):
    rol = fields.String(load_default=None, validate=validate.OneOf(["PACIENTE", "LABORATORISTA", "MEDICO", "ADMIN"]))
    buscar = fields.String(load_default=None, validate=validate.Length(max=100))


# --------------------------------------------------------------------------- citas
class FranjasQuery(Schema):
    medico_id = fields.Integer(required=True, validate=validate.Range(min=1))
    desde = fields.Date(load_default=None)
    hasta = fields.Date(load_default=None)

    @validates_schema
    def _rango(self, d, **_):
        if d.get("desde") and d.get("hasta"):
            if d["hasta"] < d["desde"]:
                raise ValidationError("'hasta' debe ser mayor o igual que 'desde'.")
            if (d["hasta"] - d["desde"]).days > 31:
                raise ValidationError("El rango máximo es de 31 días.")


class GenerarFranjasSchema(Schema):
    desde = fields.Date(required=True)
    hasta = fields.Date(required=True)

    @validates_schema
    def _rango(self, d, **_):
        if d["hasta"] < d["desde"] or (d["hasta"] - d["desde"]).days > 120:
            raise ValidationError("Rango inválido (máximo 120 días).")


class ReservaSchema(Schema):
    medico_id = fields.Integer(required=True, validate=validate.Range(min=1))
    franja_id = fields.Integer(required=True, validate=validate.Range(min=1))
    motivo = fields.String(load_default=None, validate=validate.Length(max=300))
    paciente_id = fields.Integer(load_default=None, validate=validate.Range(min=1),
                                 metadata={"description": "Solo personal (reserva en ventanilla)."})


class CitasQuery(PaginacionQuery):
    medico_id = fields.Integer(load_default=None, validate=validate.Range(min=1))
    estado = fields.String(load_default=None, validate=validate.OneOf(["RESERVADA", "CONFIRMADA", "ATENDIDA", "CANCELADA", "NO_ASISTIO"]))
    fecha = fields.Date(load_default=None)
    paciente_id = fields.Integer(load_default=None)


class CancelarCitaSchema(Schema):
    motivo = fields.String(load_default=None, validate=validate.Length(max=300))


class EstadoCitaSchema(Schema):
    estado = fields.String(required=True, validate=validate.OneOf(["CONFIRMADA", "ATENDIDA", "NO_ASISTIO"]))


class AsignarMedicoSchema(Schema):
    medico_id = fields.Integer(required=True, validate=validate.Range(min=1))


# --------------------------------------------------------------------------- solicitudes / resultados
class SolicitudSchema(Schema):
    examenes = fields.List(fields.Integer(validate=validate.Range(min=1)), required=True,
                           validate=validate.Length(min=1, max=20))
    paciente_id = fields.Integer(load_default=None, validate=validate.Range(min=1))
    descuento = fields.Decimal(load_default=0, places=2, as_string=False, validate=validate.Range(min=0))
    observaciones = fields.String(load_default=None, validate=validate.Length(max=500))

    @validates("examenes")
    def _unicos(self, v, **_):
        if len(set(v)) != len(v):
            raise ValidationError("Exámenes duplicados.")


class ActualizarSolicitudSchema(Schema):
    examenes = fields.List(fields.Integer(validate=validate.Range(min=1)), required=True,
                           validate=validate.Length(min=1, max=20))
    observaciones = fields.String(load_default=None, allow_none=True, validate=validate.Length(max=500))

    @validates("examenes")
    def _unicos(self, v, **_):
        if len(set(v)) != len(v):
            raise ValidationError("Exámenes duplicados.")


class SolicitudesQuery(PaginacionQuery):
    estado = fields.String(load_default=None, validate=validate.OneOf(["PENDIENTE_PAGO", "PAGADA", "EN_PROCESO", "COMPLETADA", "ANULADA"]))
    paciente_id = fields.Integer(load_default=None)


class MotivoSchema(Schema):
    motivo = fields.String(required=True, validate=validate.Length(min=3, max=300))


class ValorSchema(Schema):
    parametro_id = fields.Integer(required=True, validate=validate.Range(min=1))
    valor_numerico = fields.Decimal(load_default=None, allow_none=True, places=4, as_string=False,
                                    validate=validate.Range(min=-99999999, max=99999999))
    valor_texto = fields.String(load_default=None, allow_none=True, validate=validate.Length(max=200))

    @validates_schema
    def _alguno(self, d, **_):
        if d.get("valor_numerico") is None and not d.get("valor_texto"):
            raise ValidationError("Cada valor requiere valor_numerico o valor_texto.")


class ResultadoSchema(Schema):
    detalle_id = fields.Integer(required=True, validate=validate.Range(min=1))
    valores = fields.List(fields.Nested(ValorSchema), required=True, validate=validate.Length(min=1, max=100))
    conclusion = fields.String(load_default=None, validate=validate.Length(max=1000))
    es_correccion = fields.Boolean(load_default=False)

    @validates("valores")
    def _unicos(self, v, **_):
        ids = [x["parametro_id"] for x in v]
        if len(set(ids)) != len(ids):
            raise ValidationError("Parámetros duplicados.")


class ResultadosQuery(PaginacionQuery):
    estado = fields.String(load_default=None, validate=validate.OneOf(["BORRADOR", "VALIDADO", "PUBLICADO", "CORREGIDO"]))
    paciente_id = fields.Integer(load_default=None)
    fuera_rango = fields.Boolean(load_default=None)
    buscar = Busqueda(load_default=None)
    categoria_id = fields.Integer(load_default=None, validate=validate.Range(min=1))


# --------------------------------------------------------------------------- pagos
class PagoSchema(Schema):
    solicitud_id = fields.Integer(required=True, validate=validate.Range(min=1))
    metodo = fields.String(required=True, validate=validate.OneOf(METODOS_PAGO))


class ComprobanteSchema(Schema):
    numero = fields.String(required=True, validate=validate.Regexp(r"^[A-Za-z0-9\-_/.]{4,60}$",
                                                                   error="Número de comprobante: 4-60 letras, números o - _ / ."),
                           metadata={"description": "Número de comprobante o referencia de la transferencia/QR."})
    banco_origen = fields.String(load_default=None, validate=validate.Length(max=80))
    fecha = fields.Date(load_default=None)

    @validates_schema
    def _fecha(self, d, **_):
        if d.get("fecha") and d["fecha"] > date.today():
            raise ValidationError("La fecha del pago no puede ser futura.")


class ConfirmarManualSchema(Schema):
    aprobado = fields.Boolean(required=True)
    comprobante = fields.String(load_default=None, validate=validate.Length(max=120))
    motivo = fields.String(load_default=None, validate=validate.Length(max=300))

    @validates_schema
    def _motivo(self, d, **_):
        if not d["aprobado"] and not d.get("motivo"):
            raise ValidationError("Indique el motivo del rechazo.")


class PagosQuery(PaginacionQuery):
    estado = fields.String(load_default=None, validate=validate.OneOf(["PENDIENTE", "PROCESANDO", "APROBADO", "RECHAZADO", "EXPIRADO", "REEMBOLSADO"]))
    solicitud_id = fields.Integer(load_default=None)
    metodo = fields.String(load_default=None, validate=validate.OneOf(METODOS_PAGO))


# --------------------------------------------------------------------------- tratamientos
class ObservacionSchema(Schema):
    observacion = fields.String(required=True, validate=validate.Length(min=3, max=2000))


class IndicacionSchema(Schema):
    medicamento = _texto(150, required=True)
    dosis = _texto(60, required=True)
    frecuencia = _texto(60, required=True)
    duracion_dias = fields.Integer(load_default=None, validate=validate.Range(min=1, max=365))
    via = fields.String(load_default="ORAL", validate=validate.OneOf(VIAS))
    indicaciones = fields.String(load_default=None, validate=validate.Length(max=500))


class TratamientoSchema(Schema):
    paciente_id = fields.Integer(required=True, validate=validate.Range(min=1))
    solicitud_id = fields.Integer(load_default=None, validate=validate.Range(min=1))
    diagnostico = _texto(300, required=True)
    cie10 = fields.String(load_default=None, validate=validate.Regexp(r"^[A-Z]\d{2}(\.\d{1,2})?$", error="Código CIE-10 inválido."))
    descripcion = fields.String(load_default=None, validate=validate.Length(max=2000))
    fecha_inicio = fields.Date(load_default=None)
    fecha_fin = fields.Date(load_default=None)
    indicaciones = fields.List(fields.Nested(IndicacionSchema), load_default=list, validate=validate.Length(max=30))

    @validates_schema
    def _fechas(self, d, **_):
        if d.get("fecha_inicio") and d.get("fecha_fin") and d["fecha_fin"] < d["fecha_inicio"]:
            raise ValidationError("fecha_fin debe ser posterior a fecha_inicio.")


class TratamientoEdicionSchema(Schema):
    """Edición de un tratamiento activo: reemplaza los datos clínicos y la lista completa de medicamentos."""
    diagnostico = _texto(300, required=True)
    cie10 = fields.String(load_default=None, validate=validate.Regexp(r"^[A-Z]\d{2}(\.\d{1,2})?$", error="Código CIE-10 inválido."))
    descripcion = fields.String(load_default=None, validate=validate.Length(max=2000))
    fecha_fin = fields.Date(load_default=None)
    indicaciones = fields.List(fields.Nested(IndicacionSchema), load_default=list, validate=validate.Length(max=30))


class SeguimientoSchema(Schema):
    nota = fields.String(required=True, validate=validate.Length(min=3, max=2000))
    evolucion = fields.String(required=True, validate=validate.OneOf(["MEJORA", "ESTABLE", "EMPEORA", "ALTA"]))
    nuevo_estado = fields.String(load_default=None, validate=validate.OneOf(["ACTIVO", "FINALIZADO", "SUSPENDIDO"]))


class TratamientosQuery(PaginacionQuery):
    estado = fields.String(load_default=None, validate=validate.OneOf(["ACTIVO", "FINALIZADO", "SUSPENDIDO"]))
    paciente_id = fields.Integer(load_default=None)


class AuditoriaQuery(PaginacionQuery):
    tabla = fields.String(load_default=None, validate=validate.Length(max=80))
    registro_id = fields.Integer(load_default=None)


class LogsQuery(PaginacionQuery):
    nivel = fields.String(load_default=None, validate=validate.OneOf(["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"]))
    origen = fields.String(load_default=None, validate=validate.Length(max=30))


class NotificacionesQuery(PaginacionQuery):
    estado = fields.String(load_default=None, validate=validate.OneOf(["PENDIENTE", "ENVIANDO", "ENVIADA", "FALLIDA"]))


# --------------------------------------------------------------------------- catálogo de exámenes (ADMIN)
class CategoriaSchema(Schema):
    nombre = _texto(100, required=True)
    descripcion = fields.String(load_default=None, validate=validate.Length(max=250))


class TipoExamenSchema(Schema):
    codigo = fields.String(required=True, validate=validate.Regexp(r"^[A-Z0-9_-]{2,20}$",
                                                                   error="Código: 2-20 caracteres A-Z, 0-9, guion."))
    nombre = _texto(150, required=True)
    categoria_id = fields.Integer(required=True, validate=validate.Range(min=1))
    precio = fields.Decimal(required=True, places=2, as_string=False, validate=validate.Range(min=0, max=99999))
    tipo_muestra = _texto(50, required=True)
    requiere_ayuno = fields.Boolean(load_default=False)
    tiempo_entrega_horas = fields.Integer(load_default=24, validate=validate.Range(min=1, max=720))
    activo = fields.Boolean(load_default=True)
    descripcion = fields.String(load_default=None, validate=validate.Length(max=500))
    preparacion = fields.String(load_default=None, validate=validate.Length(max=500))


class ParametroSchema(Schema):
    nombre = _texto(100, required=True)
    unidad = fields.String(load_default=None, validate=validate.Length(max=30))
    valor_min = fields.Decimal(load_default=None, places=4, as_string=False)
    valor_max = fields.Decimal(load_default=None, places=4, as_string=False)
    referencia_texto = fields.String(load_default=None, validate=validate.Length(max=150))
    orden = fields.Integer(load_default=None, validate=validate.Range(min=1, max=999))

    @validates_schema
    def _rango(self, d, **_):
        if d.get("valor_min") is not None and d.get("valor_max") is not None and d["valor_min"] > d["valor_max"]:
            raise ValidationError("valor_min no puede ser mayor que valor_max.")
        if d.get("valor_min") is None and d.get("valor_max") is None and not (d.get("referencia_texto") or "").strip():
            raise ValidationError("Indique un rango numérico o una referencia en texto.")


class CatalogoQuery(Schema):
    buscar = fields.String(load_default=None, validate=validate.Length(max=80))
    categoria_id = fields.Integer(load_default=None)
    activo = fields.Boolean(load_default=None)


# --------------------------------------------------------------------------- reportes
class ReporteQuery(Schema):
    desde = fields.Date(load_default=None)
    hasta = fields.Date(load_default=None)
    formato = fields.String(load_default="json", validate=validate.OneOf(["json", "csv", "pdf"]))

    @validates_schema
    def _fechas(self, d, **_):
        if d.get("desde") and d.get("hasta") and d["hasta"] < d["desde"]:
            raise ValidationError("hasta debe ser igual o posterior a desde.")
