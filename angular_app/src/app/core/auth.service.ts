import { HttpBackend, HttpClient } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { API_BASE } from './config';

export interface Usuario {
  id: number;
  email: string;
  nombre: string;
  roles: string[];
  permisos: string[];
  paciente_id: number | null;
  medico_id: number | null;
  laboratorista_id: number | null;
}

interface Sesion { access: string; refresh: string; usuario: Usuario; }

/** Sesión JWT. El sistema transaccional es para laboratoristas, médicos y administradores. */
@Injectable({ providedIn: 'root' })
export class AuthService {
  // HttpClient sin interceptores para login/refresh (evita bucles)
  private readonly http = new HttpClient(inject(HttpBackend));
  private readonly router = inject(Router);
  private readonly sesion = signal<Sesion | null>(this.leer());
  private refrescando: Promise<boolean> | null = null;

  readonly usuario = computed(() => this.sesion()?.usuario ?? null);
  readonly autenticado = computed(() => !!this.sesion());
  readonly rol = computed<'ADMIN' | 'MEDICO' | 'LABORATORISTA' | null>(() => {
    const u = this.usuario();
    if (!u) return null;
    if (u.roles.includes('ADMIN')) return 'ADMIN';
    if (u.roles.includes('MEDICO') && u.medico_id) return 'MEDICO';
    if (u.roles.includes('LABORATORISTA') && u.laboratorista_id) return 'LABORATORISTA';
    return null;
  });

  get accessToken(): string | null { return this.sesion()?.access ?? null; }

  rutaInicio(): string {
    switch (this.rol()) {
      case 'ADMIN': return '/admin';
      case 'MEDICO': return '/medico';
      case 'LABORATORISTA': return '/laboratorio';
      default: return '/sin-acceso';
    }
  }

  async login(email: string, password: string): Promise<void> {
    const r = await firstValueFrom(this.http.post<any>(`${API_BASE}/api/auth/login`, { email, password }));
    this.guardar(r);
  }

  /** Renueva el access token con el refresh token (una sola renovación concurrente). */
  refrescar(): Promise<boolean> {
    const s = this.sesion();
    if (!s) return Promise.resolve(false);
    this.refrescando ??= firstValueFrom(
      this.http.post<any>(`${API_BASE}/api/auth/refresh`, {}, { headers: { Authorization: `Bearer ${s.refresh}` } }),
    ).then(r => { this.guardar(r); return true; })
     .catch(() => false)
     .finally(() => (this.refrescando = null));
    return this.refrescando;
  }

  async logout(): Promise<void> {
    const s = this.sesion();
    if (s) {
      try {
        await firstValueFrom(this.http.post(`${API_BASE}/api/auth/logout`, {}, { headers: { Authorization: `Bearer ${s.refresh}` } }));
      } catch { /* sesión ya inválida */ }
    }
    this.limpiar();
    await this.router.navigateByUrl('/login');
  }

  limpiar(): void {
    this.sesion.set(null);
    try { localStorage.removeItem('sesion_angular'); } catch { /* sin almacenamiento */ }
  }

  private guardar(r: any): void {
    const s: Sesion = { access: r.access_token, refresh: r.refresh_token, usuario: r.usuario };
    this.sesion.set(s);
    try { localStorage.setItem('sesion_angular', JSON.stringify(s)); } catch { /* sin almacenamiento */ }
  }

  private leer(): Sesion | null {
    try { return JSON.parse(localStorage.getItem('sesion_angular') ?? 'null'); } catch { return null; }
  }
}
