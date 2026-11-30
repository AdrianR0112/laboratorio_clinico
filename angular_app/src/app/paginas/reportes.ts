import { AuthService } from '../core/auth.service';
import { Component, DestroyRef, QueryList, ViewChildren, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { Subject, debounceTime } from 'rxjs';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { ConsultaAuto, parametros } from '../shared/consulta-auto';
import { hoyEcuador, rangoFechas } from '../shared/reglas-entrada';
import { ApiService, Json } from '../core/api.service';
import { API_BASE } from '../core/config';
import { dinero, fecha, fechaHora } from '../shared/formato';

const DINERO = new Set(['total', 'monto']);
const NUMEROS = new Set(['total', 'monto', 'pagos', 'resultados', 'publicados', 'borradores',
  'corregidos', 'fuera_rango', 'horas_promedio', 'solicitudes', 'reservadas', 'confirmadas',
  'atendidas', 'canceladas', 'no_asistio']);
interface ConsultaReporte { clave: string; desde: string; hasta: string; }
function diasAntes(iso: string, dias: number): string {
  const d = new Date(iso + 'T00:00:00Z');
  d.setUTCDate(d.getUTCDate() - dias);
  return d.toISOString().slice(0, 10);
}

@Component({
  imports: [CampoDirective, FormsModule, MatIconModule, MatProgressBarModule],
  templateUrl: './reportes.html',
  styleUrls: ['./gestion.scss', './medico-compartido.scss'],
})
export class Reportes {
  protected auth = inject(AuthService);
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private api = inject(ApiService);
  private http = inject(HttpClient);
  private destroyRef = inject(DestroyRef);
  private cambios$ = new Subject<void>();
  protected clave = '';
  protected hasta = hoyEcuador();
  protected desde = diasAntes(this.hasta, 30);
  protected descargando = signal<'pdf' | 'csv' | null>(null);
  private errorLocal = signal('');
  private auto = new ConsultaAuto<Json | null, ConsultaReporte>(null, null,
    q => this.http.get<Json>(API_BASE + '/api/reportes/' + q.clave, {
      params: parametros({ desde: q.desde, hasta: q.hasta, formato: 'json' }),
    }));
  private opciones = new ConsultaAuto<Json[], boolean>([], true,
    () => this.http.get<Json[]>(API_BASE + '/api/reportes'), xs => {
      if (!xs.some(r => r['clave'] === this.clave)) {
        this.clave = xs[0]?.['clave'] ?? '';
        this.cambiarFiltros();
      }
    }, 60_000);
  protected disponibles = this.opciones.datos;
  protected datos = this.auto.datos;
  protected cargandoOpciones = this.opciones.inicial;
  protected cargando = this.auto.inicial;
  protected ocupado = computed(() => this.descargando() !== null);
  protected error = computed(() => this.errorLocal() || this.auto.error() || this.opciones.error() ||
    (this.opciones.listo() && !this.disponibles().length ? 'No hay reportes disponibles para tu cuenta.' : ''));
  protected f = fecha;

  constructor() {
    this.cambios$.pipe(debounceTime(400), takeUntilDestroyed(this.destroyRef)).subscribe(() => {
      const q = this.consulta(false);
      this.auto.cambiar(q);
    });
  }
  protected cambiarFiltros(): void {
    this.errorLocal.set('');
    this.auto.cambiar(null);
    this.cambios$.next();
  }
  private consulta(mostrar: boolean): ConsultaReporte | null {
    if (!validarCampos(this.campos, mostrar)) return null;
    if (!this.disponibles().some(r => r['clave'] === this.clave)) return null;
    const invalido = rangoFechas(this.desde, this.hasta);
    if (invalido) { this.errorLocal.set(invalido); return null; }
    const hasta = this.hasta || hoyEcuador();
    const desde = this.desde || diasAntes(hasta, 30);
    const error = rangoFechas(desde, hasta, 366);
    if (error) { this.errorLocal.set(error); return null; }
    return { clave: this.clave, desde, hasta };
  }
  async descargar(formato: 'pdf' | 'csv'): Promise<void> {
    if (this.ocupado()) return;
    const q = this.consulta(true);
    if (!q) return;
    const liberar = this.auto.pausar();
    this.descargando.set(formato);
    this.errorLocal.set('');
    try {
      const params = new URLSearchParams({ desde: q.desde, hasta: q.hasta, formato }).toString();
      await this.api.descargar('/api/reportes/' + q.clave + '?' + params,
        'reporte_' + q.clave + '_' + q.desde + '_' + q.hasta + '.' + formato);
      this.api.ok('Reporte ' + formato.toUpperCase() + ' descargado');
    } catch (e) {
      this.errorLocal.set('No se pudo descargar el archivo. Inténtalo nuevamente.');
      this.api.fallo(e);
    } finally { this.descargando.set(null); liberar(); }
  }
  protected hayTotales(d: Json): boolean { return Object.keys(d['totales'] ?? {}).length > 0; }
  protected esNumero(campo: string): boolean { return NUMEROS.has(campo); }
  protected celda(campo: string, v: unknown): string {
    if (v === null || v === undefined || v === '') return '—';
    if (DINERO.has(campo) && (this.datos()?.['reporte'] ?? this.clave) !== 'citas') return dinero(v);
    if (campo === 'fecha') return fecha(v);
    if (campo.startsWith('fecha_')) return fechaHora(v);
    return String(v);
  }
}

