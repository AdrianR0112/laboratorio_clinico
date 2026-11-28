/** Utilidades de formato (las fechas de la API llegan en UTC sin zona). */
export function fecha(v: unknown): string {
  if (!v) return '—';
  const d = new Date(String(v).length <= 10 ? `${v}T00:00:00` : String(v));
  return isNaN(+d) ? String(v) : d.toLocaleDateString('es-EC');
}

export function fechaHora(v: unknown): string {
  if (!v) return '—';
  let s = String(v);
  if (s.includes('T') && !/[zZ]|[+-]\d\d:\d\d$/.test(s)) s += 'Z';
  const d = new Date(s);
  return isNaN(+d) ? String(v) : d.toLocaleString('es-EC', { dateStyle: 'short', timeStyle: 'short' });
}

export const hora = (v: unknown) => (v ? String(v).substring(0, 5) : '—');
export const dinero = (v: unknown) => `$${Number(v ?? 0).toFixed(2)}`;
export const num = (v: unknown) => (v === null || v === undefined ? '—' : String(Number(v)));
export const hoyIso = () => new Date().toLocaleDateString('en-CA');

export function claseEstado(e: string | null | undefined): string {
  const verde = ['APROBADO', 'PUBLICADO', 'CORREGIDO', 'COMPLETADA', 'COMPLETADO', 'ATENDIDA', 'PAGADA', 'CONFIRMADA', 'FINALIZADO', 'OK', 'ENVIADA', 'UP'];
  const rojo = ['RECHAZADO', 'CANCELADA', 'EXPIRADO', 'ANULADA', 'NO_ASISTIO', 'SUSPENDIDO', 'FALLIDA', 'ERROR', 'FALLIDO', 'DOWN'];
  const ambar = ['PENDIENTE_PAGO', 'PENDIENTE', 'PROCESANDO', 'BORRADOR', 'MUESTRA_TOMADA', 'EN_ANALISIS', 'EN_PROCESO', 'RESERVADA'];
  if (verde.includes(e ?? '')) return 'estado verde';
  if (rojo.includes(e ?? '')) return 'estado rojo';
  if (ambar.includes(e ?? '')) return 'estado ambar';
  return 'estado azul';
}
