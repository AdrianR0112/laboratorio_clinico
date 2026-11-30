import { HttpClient } from '@angular/common/http';
import { Observable, forkJoin, map } from 'rxjs';
import { Json } from '../core/api.service';
import { todas } from './consulta-auto';

/** Solo resultados publicados/corregidos, incluyendo todas las páginas de la API. */
export function leerResultados(http: HttpClient, alterados: boolean): Observable<Json[]> {
  const filtro = alterados ? { fuera_rango: true } : {};
  return forkJoin([
    todas(http, '/api/resultados', { ...filtro, estado: 'PUBLICADO' }, 'resultado_id'),
    todas(http, '/api/resultados', { ...filtro, estado: 'CORREGIDO' }, 'resultado_id'),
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

