import { HttpClient } from '@angular/common/http';
import { Observable, forkJoin, map } from 'rxjs';
import { Json } from '../core/api.service';
import { todas } from './consulta-auto';
import { validarValor } from './reglas-entrada';

/** Solo resultados publicados/corregidos, incluyendo todas las páginas de la API. */
/** Resultados publicados y corregidos (los que el médico puede consultar). */
export function leerResultados(http: HttpClient): Observable<Json[]> {
  return forkJoin([
    todas(http, '/api/resultados', { estado: 'PUBLICADO' }, 'resultado_id'),
    todas(http, '/api/resultados', { estado: 'CORREGIDO' }, 'resultado_id'),
  ]).pipe(map(([publicados, corregidos]) => {
    // Si un resultado cambia de estado durante la lectura, prevalece la versión corregida.
    const unicos = [...new Map([...publicados, ...corregidos].map(r => [r['resultado_id'], r])).values()];
    return unicos.filter(r => ['PUBLICADO', 'CORREGIDO'].includes(r['estado']))
      .sort((a, b) => instante(b['fecha_validacion'] || b['fecha_resultado']) -
        instante(a['fecha_validacion'] || a['fecha_resultado']) ||
        Number(b['resultado_id']) - Number(a['resultado_id']));
  }));
}
function instante(valor: unknown): number {
  const t = Date.parse(String(valor ?? ''));
  return Number.isFinite(t) ? t : 0;
}
export function iniciales(nombre: unknown): string {
  return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2)
    .map(p => p[0]).join('').toUpperCase() || '?';
}
export function limitarPagina(pagina: number, total: number): number {
  return Math.min(Math.max(1, Math.floor(pagina) || 1), Math.max(1, Math.ceil(total / 25)));
}


// ------------------------------------------------------------------ filtros locales del médico
/** Texto comparable sin mayúsculas ni tildes. */
export function normalizar(v: unknown): string {
  return String(v ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim();
}
/** Misma regla que el campo appCampo="busqueda": letras, números, espacios y ' . -, hasta 60. */
export function busquedaValida(v: unknown): boolean {
  return !validarValor(v, { tipo: 'busqueda', max: 60 });
}
/** ¿Alguno de los campos contiene el texto buscado? */
export function coincide(texto: string, campos: unknown[]): boolean {
  const t = normalizar(texto);
  return !t || campos.some(c => normalizar(c).includes(t));
}
export const PERIODOS = [
  { valor: '', texto: 'Cualquier fecha', dias: 0 },
  { valor: 'HOY', texto: 'Hoy', dias: 1 },
  { valor: '7', texto: 'Últimos 7 días', dias: 7 },
  { valor: '30', texto: 'Últimos 30 días', dias: 30 },
  { valor: '90', texto: 'Últimos 3 meses', dias: 90 },
] as const;
/** ¿La fecha cae dentro del periodo (días hacia atrás desde hoy, incluido hoy)? */
export function enPeriodo(fecha: unknown, periodo: string): boolean {
  const p = PERIODOS.find(x => x.valor === periodo);
  if (!p || !p.dias) return true;
  const t = Date.parse(String(fecha ?? ''));
  if (!Number.isFinite(t)) return false;
  const desde = new Date();
  desde.setHours(0, 0, 0, 0);
  desde.setDate(desde.getDate() - (p.dias - 1));
  return t >= desde.getTime();
}
