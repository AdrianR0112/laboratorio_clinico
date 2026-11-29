import { HttpClient, HttpErrorResponse, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { MatSnackBar } from '@angular/material/snack-bar';
import { firstValueFrom } from 'rxjs';
import { API_BASE } from './config';

export type Json = Record<string, any>;
export interface Pagina<T = Json> { items: T[]; page: number; size: number; total: number; }
export interface ConEtag<T = Json> { datos: T; etag: string | null; }

/** Error de la API con el formato {status, mensaje, codigo, detalle}. */
export class ApiError extends Error {
  constructor(public status: number, mensaje: string, public codigo?: any, public detalle?: any) { super(mensaje); }
  get conflictoConcurrencia(): boolean { return this.codigo === 50020; }
}

@Injectable({ providedIn: 'root' })
export class ApiService {
  private readonly http = inject(HttpClient);
  private readonly snack = inject(MatSnackBar);

  private params(q?: Json): HttpParams {
    let p = new HttpParams();
    for (const [k, v] of Object.entries(q ?? {})) if (v !== null && v !== undefined && v !== '') p = p.set(k, String(v));
    return p;
  }

  private error(e: unknown): ApiError {
    if (e instanceof HttpErrorResponse) {
      const d = e.error;
      if (d && typeof d === 'object' && d.mensaje) return new ApiError(e.status, d.mensaje, d.codigo, d.detalle);
      if (e.status === 0) return new ApiError(0, `No se pudo conectar con la API (${API_BASE}).`);
      return new ApiError(e.status, `Error de comunicación (${e.status}).`);
    }
    return new ApiError(0, String(e));
  }

  async get<T = Json>(ruta: string, q?: Json): Promise<T> {
    try { return await firstValueFrom(this.http.get<T>(API_BASE + ruta, { params: this.params(q) })); }
    catch (e) { throw this.error(e); }
  }

  async getEtag<T = Json>(ruta: string): Promise<ConEtag<T>> {
    try {
      const r = await firstValueFrom(this.http.get<T>(API_BASE + ruta, { observe: 'response' }));
      return { datos: r.body as T, etag: r.headers.get('ETag') };
    } catch (e) { throw this.error(e); }
  }

  async items<T = Json>(ruta: string, q?: Json): Promise<T[]> {
    return (await this.get<Pagina<T>>(ruta, { size: 100, ...q })).items;
  }

  async post<T = Json>(ruta: string, cuerpo: Json = {}, h: { ifMatch?: string | null; idempotencia?: string } = {}): Promise<T> {
    return this.enviar<T>('POST', ruta, cuerpo, h);
  }

  async patch<T = Json>(ruta: string, cuerpo: Json, h: { ifMatch?: string | null } = {}): Promise<T> {
    return this.enviar<T>('PATCH', ruta, cuerpo, h);
  }

  async put<T = Json>(ruta: string, cuerpo: Json): Promise<T> { return this.enviar<T>('PUT', ruta, cuerpo, {}); }

  async postEtag<T = Json>(ruta: string, cuerpo: Json): Promise<ConEtag<T>> {
    try {
      const r = await firstValueFrom(this.http.post<T>(API_BASE + ruta, cuerpo, { observe: 'response' }));
      return { datos: r.body as T, etag: r.headers.get('ETag') };
    } catch (e) { throw this.error(e); }
  }

  /** PUT/POST/DELETE que devuelve el cuerpo y el nuevo ETag (edición con control optimista). */
  async enviarEtag<T = Json>(metodo: 'POST' | 'PUT' | 'DELETE', ruta: string, cuerpo: Json | null = null,
                             ifMatch?: string | null): Promise<ConEtag<T>> {
    const headers: Record<string, string> = ifMatch ? { 'If-Match': ifMatch } : {};
    try {
      const r = await firstValueFrom(this.http.request<T>(metodo, API_BASE + ruta, { body: cuerpo ?? undefined, headers, observe: 'response' }));
      return { datos: r.body as T, etag: r.headers.get('ETag') };
    } catch (e) { throw this.error(e); }
  }

  private async enviar<T>(metodo: string, ruta: string, cuerpo: Json, h: { ifMatch?: string | null; idempotencia?: string }): Promise<T> {
    const headers: Record<string, string> = {};
    if (h.ifMatch) headers['If-Match'] = h.ifMatch;
    if (h.idempotencia) headers['Idempotency-Key'] = h.idempotencia;
    try { return await firstValueFrom(this.http.request<T>(metodo, API_BASE + ruta, { body: cuerpo, headers })); }
    catch (e) { throw this.error(e); }
  }

  async descargar(ruta: string, nombre: string): Promise<void> {
    try {
      const blob = await firstValueFrom(this.http.get(API_BASE + ruta, { responseType: 'blob' }));
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url; a.download = nombre; a.click();
      URL.revokeObjectURL(url);
    } catch (e) { throw this.error(e); }
  }

  clave(): string { return crypto.randomUUID().replaceAll('-', ''); }

  // ---------------------------------------------------------------- mensajes
  ok(msg: string): void { this.snack.open(msg, 'OK', { duration: 3500 }); }

  fallo(e: unknown): void {
    let msg = e instanceof Error ? e.message : String(e);
    if (e instanceof ApiError && e.detalle && typeof e.detalle === 'object') {
      msg += ' — ' + Object.entries(e.detalle).map(([k, v]) => `${k}: ${Array.isArray(v) ? v.join(', ') : JSON.stringify(v)}`).join('; ');
    }
    if (e instanceof ApiError && e.conflictoConcurrencia) msg = 'El registro fue modificado por otro usuario. Se recargaron los datos actuales.';
    this.snack.open(msg, 'Cerrar', { duration: 7000, panelClass: 'snack-error' });
  }

  /** Ejecuta una acción mostrando éxito/errores. Devuelve true si tuvo éxito. */
  async ejecutar(accion: () => Promise<unknown>, exito?: string): Promise<boolean> {
    try { await accion(); if (exito) this.ok(exito); return true; }
    catch (e) { this.fallo(e); return false; }
  }
}
