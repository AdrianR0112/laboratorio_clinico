export type TipoCampo =
  | 'texto' | 'nombre' | 'correo' | 'clave' | 'cedula' | 'telefono'
  | 'codigo' | 'registro' | 'comprobante' | 'cie10' | 'tabla' | 'origen'
  | 'entero' | 'decimal' | 'fecha' | 'busqueda';

export interface ReglaCampo {
  tipo: TipoCampo;
  max: number;
  min?: number;
  requerido?: boolean;
  multilinea?: boolean;
  minimo?: number;
  maximo?: number;
  decimales?: number;
  desde?: string;
  hasta?: string;
}

// No se eliminan caracteres de una contraseña ni se convierte su contenido.
// Texto clínico admite puntuación y símbolos científicos; no controles ni emojis.
const EMOJI = /[\p{Extended_Pictographic}\p{Regional_Indicator}\p{Emoji_Modifier}\uFE0E\uFE0F\u20E3]/u;
const INVISIBLE = /[\p{Cf}\p{Cs}\p{Co}\p{Cn}]/u;
const CONTROLES = /[\u0000-\u0008\u000B-\u001F\u007F-\u009F]/u;
export const CORREO_CARACTERES = /^[A-Za-z0-9.!#$%&'*+/=?^_\x60{|}~@-]*$/;

export function caracteres(valor: string, r: ReglaCampo): string {
  if (valor.length > r.max) return 'Máximo ' + r.max + ' caracteres; no se recorta el contenido.';
  if (INVISIBLE.test(valor) || EMOJI.test(valor) || CONTROLES.test(valor) ||
      (!r.multilinea && /[\n\r]/.test(valor))) {
    return 'No se permiten emojis, caracteres invisibles ni controles.';
  }
  // Los espacios ASCII y saltos de línea son los únicos separadores admitidos.
  if (/[^\S \n]/u.test(valor)) return 'Usa espacios normales; no tabulaciones ni espacios invisibles.';
  const patrones: Partial<Record<TipoCampo, RegExp>> = {
    nombre: /^[\p{L}\p{M} '’.-]*$/u,
    // Búsquedas: letras, números, espacios y ' . - (sin comodines % _ ni otros símbolos).
    busqueda: /^[\p{L}\p{M}0-9 '’.-]*$/u,
    correo: CORREO_CARACTERES,
    clave: /^[\x21-\x7E]*$/,
    cedula: /^[0-9]*$/,
    telefono: /^[0-9]*$/,
    codigo: /^[A-Za-z0-9_-]*$/,
    registro: /^[A-Za-z0-9._/-]*$/,
    comprobante: /^[A-Za-z0-9._/-]*$/,
    cie10: /^[A-Za-z0-9.]*$/,
    tabla: /^[A-Za-z0-9_.]*$/,
    origen: /^[A-Za-z0-9_.-]*$/,
    entero: /^[0-9]*$/,
    decimal: /^-?[0-9]*(?:\.[0-9]*)?$/,
  };
  if (r.tipo === 'decimal') {
    if ((r.minimo ?? -1) >= 0 && valor.startsWith('-')) return 'No se permiten valores negativos.';
    if ((valor.split('.')[1]?.length ?? 0) > (r.decimales ?? 4)) {
      return 'Usa como máximo ' + (r.decimales ?? 4) + ' decimales.';
    }
  }
  return patrones[r.tipo] && !patrones[r.tipo]!.test(valor)
    ? 'Este campo contiene caracteres no permitidos.' : '';
}

export function correoValido(v: string): boolean {
  if (!CORREO_CARACTERES.test(v) || v.length > 150) return false;
  const partes = v.split('@');
  if (partes.length !== 2) return false;
  const [local, dominio] = partes;
  if (!local || local.length > 64 || local.startsWith('.') ||
      local.endsWith('.') || local.includes('..')) return false;
  const etiquetas = dominio.split('.');
  return etiquetas.length >= 2 && etiquetas.every(
    x => /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(x)
  ) && /^(?:[A-Za-z]{2,63}|xn--[A-Za-z0-9-]+)$/.test(etiquetas.at(-1)!);
}

export function fechaValida(v: string): boolean {
  if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(v) || v.startsWith('0000')) return false;
  const d = new Date(v + 'T00:00:00Z');
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === v;
}

export function hoyEcuador(): string {
  const partes = new Intl.DateTimeFormat('en-US', {
    timeZone: 'America/Guayaquil', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(new Date());
  const p = (tipo: string) => partes.find(x => x.type === tipo)!.value;
  return p('year') + '-' + p('month') + '-' + p('day');
}

export function rangoFechas(desde: string, hasta: string, maxDias?: number): string {
  if ((desde && !fechaValida(desde)) || (hasta && !fechaValida(hasta))) return 'Ingresa fechas válidas.';
  if (desde && hasta && desde > hasta) return 'Desde no puede ser posterior a Hasta.';
  if (desde && hasta && maxDias !== undefined &&
      (Date.parse(hasta + 'T00:00:00Z') - Date.parse(desde + 'T00:00:00Z')) / 86400000 > maxDias) {
    return 'El rango máximo es de ' + maxDias + ' días.';
  }
  return '';
}

export function validarValor(valor: unknown, r: ReglaCampo): string {
  const s = valor === null || valor === undefined ? '' : String(valor);
  const v = r.tipo === 'clave' ? s : s.trim();
  const restriccion = caracteres(s, r);
  if (restriccion) return restriccion;
  if (!v) return r.requerido ? 'Completa este campo.' : '';
  if (v.length < (r.min ?? 0)) return 'Mínimo ' + r.min + ' caracteres.';
  switch (r.tipo) {
    case 'nombre':
      if (!/^\p{L}[\p{L}\p{M}]*(?:[ '’.-]+\p{L}[\p{L}\p{M}]*\.?)*$/u.test(v)) {
        return 'Escribe un nombre con letras; admite tildes, espacios, apóstrofes y guiones.';
      }
      break;
    case 'correo': if (!correoValido(s)) return 'Ingresa un correo válido.'; break;
    case 'clave':
      if (s.length < 8 || !/[A-Z]/.test(s) || !/[a-z]/.test(s) || !/[0-9]/.test(s)) {
        return 'Usa 8–64 caracteres, con mayúscula, minúscula y número; se permiten signos ASCII.';
      }
      break;
    case 'cedula': if (!/^(?:[0-9]{10}|[0-9]{13})$/.test(s)) return 'Usa 10 dígitos de cédula o 13 de RUC.'; break;
    case 'telefono': if (!/^0[0-9]{8,9}$/.test(s)) return 'Usa 9 o 10 dígitos comenzando por 0.'; break;
    case 'codigo': if (!/^[A-Z0-9_-]{2,20}$/.test(s)) return 'Usa 2–20 letras MAYÚSCULAS, números, _ o -.'; break;
    case 'cie10': if (!/^[A-Za-z][0-9]{2}(?:\.[0-9]{1,2})?$/.test(s)) return 'Formato CIE-10: E11 o E11.9.'; break;
    case 'tabla': if (!/^[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)?$/.test(s)) return 'Usa tabla o esquema.tabla.'; break;
    case 'entero':
    case 'decimal': {
      if (!(r.tipo === 'entero' ? /^[0-9]+$/ : /^-?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$/).test(s)) {
        return 'Ingresa un número completo con punto decimal, sin exponentes.';
      }
      const n = Number(s);
      if (!Number.isFinite(n) || (r.tipo === 'entero' && !Number.isSafeInteger(n))) return 'Número fuera de rango.';
      if (r.minimo !== undefined && n < r.minimo) return 'El mínimo es ' + r.minimo + '.';
      if (r.maximo !== undefined && n > r.maximo) return 'El máximo es ' + r.maximo + '.';
      break;
    }
    case 'fecha':
      if (!fechaValida(s)) return 'Ingresa una fecha válida.';
      if (r.desde && s < r.desde) return 'Fecha mínima: ' + r.desde + '.';
      if (r.hasta && s > r.hasta) return 'Fecha máxima: ' + r.hasta + '.';
  }
  return '';
}

