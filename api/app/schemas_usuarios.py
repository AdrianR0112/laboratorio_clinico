"""Validación del editor administrativo de cuentas y fichas existentes."""
import re
import unicodedata
from marshmallow import Schema, fields, validate, validates_schema, ValidationError
from .schemas import Cedula, PersonalSchema

ROLES = ("ADMIN", "MEDICO", "LABORATORISTA", "PACIENTE")


def nombre(valor):
    if not valor.strip() or any(not (unicodedata.category(c).startswith(("L", "M")) or c in " '-’") for c in valor):
        raise ValidationError("Use letras, espacios, apóstrofos o guiones.")


def texto(valor):
    if any(unicodedata.category(c).startswith("C") or unicodedata.category(c)=="So" for c in valor):
        raise ValidationError("No se admiten emojis ni caracteres de control.")


class PerfilUsuarioSchema(Schema):
    tipo = fields.String(required=True, validate=validate.OneOf(["PACIENTE", "MEDICO", "LABORATORISTA"]))
    id = fields.Integer(required=True, strict=True, validate=validate.Range(min=1))
    cedula = Cedula(required=True)
    nombres = fields.String(required=True, validate=[validate.Length(min=1,max=100), nombre])
    apellidos = fields.String(required=True, validate=[validate.Length(min=1,max=100), nombre])
    telefono = fields.String(load_default=None, allow_none=True, validate=validate.Regexp(r"^0[0-9]{8,9}$"))
    especialidad_id = fields.Integer(load_default=None, allow_none=True, strict=True, validate=validate.Range(min=1))
    registro_profesional = fields.String(load_default=None, allow_none=True, validate=validate.Regexp(r"^[A-Za-z0-9._/-]{3,30}$"))
    area = fields.String(load_default=None, allow_none=True, validate=[validate.Length(max=80), texto])

    @validates_schema
    def validar_perfil(self, d, **kw):
        if d['tipo']=='MEDICO' and (not d['especialidad_id'] or not d['registro_profesional']):
            raise ValidationError('El médico requiere especialidad y registro profesional.')
        if d['tipo']=='LABORATORISTA' and not d['registro_profesional']:
            raise ValidationError('El laboratorista requiere registro profesional.')
        if d['tipo']!='MEDICO' and d['especialidad_id'] is not None:
            raise ValidationError('La especialidad corresponde al perfil médico.')
        if d['tipo']=='PACIENTE' and d['registro_profesional'] is not None:
            raise ValidationError('El paciente no tiene registro profesional.')
        if d['tipo']!='LABORATORISTA' and d['area'] is not None:
            raise ValidationError('El área corresponde al perfil laboratorista.')


class EditarUsuarioSchema(Schema):
    email = fields.Email(required=True, validate=validate.Length(max=150))
    activo = fields.Boolean(required=True)
    roles = fields.List(fields.String(validate=validate.OneOf(ROLES)), required=True, validate=validate.Length(min=1,max=4))
    perfiles = fields.List(fields.Nested(PerfilUsuarioSchema), required=True, validate=validate.Length(max=3))

    @validates_schema
    def validar(self, d, **kw):
        if len(set(d['roles']))!=len(d['roles']):
            raise ValidationError('No repita roles.')
        tipos=[p['tipo'] for p in d['perfiles']]
        if len(set(tipos))!=len(tipos):
            raise ValidationError('No repita fichas del mismo tipo.')
        if not re.fullmatch(r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~@-]+",d['email']):
            raise ValidationError('El correo no admite espacios, emojis ni caracteres de control.')


class AltaPersonalSchema(PersonalSchema):
    # Toda cuenta de personal, incluido el administrador, queda ligada a una persona por su cédula.
    cedula = Cedula(required=True)
    nombres = fields.String(required=True, validate=[validate.Length(min=1,max=100), nombre])
    apellidos = fields.String(required=True, validate=[validate.Length(min=1,max=100), nombre])

    @validates_schema
    def validar_identidad(self,d,**kw):
        if d['rol']=='ADMIN' and any(d.get(k) for k in ('area','registro_profesional','especialidad_id')):
            raise ValidationError('La cuenta administrativa no lleva datos profesionales.')


class CambioRolSchema(Schema):
    rol = fields.String(required=True, validate=validate.OneOf(["MEDICO", "LABORATORISTA", "ADMIN"]))
    especialidad_id = fields.Integer(load_default=None, allow_none=True, strict=True, validate=validate.Range(min=1))
    registro_profesional = fields.String(load_default=None, allow_none=True, validate=validate.Regexp(r"^[A-Za-z0-9._/-]{3,30}$"))
    area = fields.String(load_default=None, allow_none=True, validate=[validate.Length(max=80), texto])
