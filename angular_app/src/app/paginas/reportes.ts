import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { ApiService, Json } from '../core/api.service';
import { dinero, fecha, fechaHora, hoyIso } from '../shared/formato';

const DINERO = new Set(['total', 'monto']);

/** Reportes (GET /api/reportes): vista previa en tabla y descarga en PDF o CSV. Cada rol ve los reportes que le corresponden. */
@Component({
  imports: [FormsModule, MatCardModule, MatButtonModule, MatIconModule, MatFormFieldModule, MatInputModule, MatSelectModule, MatProgressBarModule],
  template: `
    <div class="titulo"><h2>Reportes</h2></div>
    <mat-card><mat-card-content>
      <div class="filtros">
        <mat-form-field class="rep"><mat-label>Reporte</mat-label>
          <mat-select [(ngModel)]="clave" (selectionChange)="datos.set(null)">
            @for (r of disponibles(); track r.clave) { <mat-option [value]="r.clave">{{ r.titulo }}</mat-option> }</mat-select></mat-form-field>
        <mat-form-field><mat-label>Desde</mat-label><input matInput type="date" [(ngModel)]="desde"></mat-form-field>
        <mat-form-field><mat-label>Hasta</mat-label><input matInput type="date" [(ngModel)]="hasta"></mat-form-field>
        <button mat-flat-button [disabled]="!clave || cargando()" (click)="generar()"><mat-icon>table_view</mat-icon>Generar</button>
        <button mat-stroked-button [disabled]="!clave" (click)="descargar('pdf')"><mat-icon>picture_as_pdf</mat-icon>PDF</button>
        <button mat-stroked-button [disabled]="!clave" (click)="descargar('csv')"><mat-icon>download</mat-icon>CSV</button>
      </div>
    </mat-card-content></mat-card>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    @if (datos(); as d) {
      <h3>{{ d.titulo }} <small>· {{ f(d.desde) }} – {{ f(d.hasta) }} · {{ d.total_filas }} filas</small></h3>
      <div class="desplazar">
        <table class="tabla">
          <thead><tr>@for (c of d.columnas; track c.campo) { <th>{{ c.titulo }}</th> }</tr></thead>
          <tbody>
            @for (fila of d.filas; track $index) {
              <tr>@for (c of d.columnas; track c.campo) { <td>{{ celda(c.campo, fila[c.campo]) }}</td> }</tr>
            } @empty { <tr><td [attr.colspan]="d.columnas.length" class="vacio">Sin registros en el periodo.</td></tr> }
            @if (d.filas.length && hayTotales(d)) {
              <tr class="tot">@for (c of d.columnas; track c.campo; let i = $index) {
                <td>{{ i === 0 ? 'TOTAL' : (d.totales[c.campo] !== undefined ? celda(c.campo, d.totales[c.campo]) : '') }}</td> }</tr>
            }
          </tbody>
        </table>
      </div>
      <p class="nota">Las descargas quedan registradas (usuario, fecha y hash SHA-256) en laboratorio.reportes_pdf.</p>
    }`,
  styles: `.filtros { display: flex; gap: 12px; flex-wrap: wrap; align-items: center; } .rep { min-width: 320px; flex: 1; }
           .desplazar { overflow-x: auto; } .tot td { font-weight: 600; background: var(--mat-sys-surface-container); }
           h3 small, .nota { color: var(--mat-sys-on-surface-variant); font-weight: 400; font-size: 13px; }`,
})
export class Reportes {
  private api = inject(ApiService);
  protected disponibles = signal<Json[]>([]);
  protected datos = signal<Json | null>(null);
  protected cargando = signal(false);
  protected clave = '';
  protected hasta = hoyIso();
  protected desde = new Date(Date.now() - 30 * 864e5).toLocaleDateString('en-CA');
  protected f = fecha;

  constructor() {
    this.api.get<Json[]>('/api/reportes').then(r => { this.disponibles.set(r); this.clave = r[0]?.['clave'] ?? ''; })
      .catch(e => this.api.fallo(e));
  }

  private query(formato: string): Json { return { desde: this.desde, hasta: this.hasta, formato }; }

  async generar() {
    this.cargando.set(true);
    try { this.datos.set(await this.api.get(`/api/reportes/${this.clave}`, this.query('json'))); }
    catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  async descargar(formato: 'pdf' | 'csv') {
    const q = new URLSearchParams(this.query(formato)).toString();
    await this.api.ejecutar(() => this.api.descargar(`/api/reportes/${this.clave}?${q}`,
      `reporte_${this.clave}_${this.desde}_${this.hasta}.${formato}`), `Reporte ${formato.toUpperCase()} descargado`);
  }

  protected hayTotales(d: Json) { return Object.keys(d['totales'] ?? {}).length > 0; }

  protected celda(campo: string, v: unknown): string {
    if (v === null || v === undefined || v === '') return '—';
    if (DINERO.has(campo) && this.clave !== 'citas') return dinero(v);
    if (campo === 'fecha') return fecha(v);
    if (campo.startsWith('fecha_')) return fechaHora(v);
    return String(v);
  }
}
