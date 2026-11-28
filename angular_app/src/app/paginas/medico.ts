import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatButtonToggleModule } from '@angular/material/button-toggle';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { ApiService, Json } from '../core/api.service';
import { EstadoComponent } from '../shared/componentes';
import { fecha, fechaHora } from '../shared/formato';

/** Bandeja del médico: resultados publicados con filtro de valores alterados. */
@Component({
  imports: [FormsModule, RouterLink, MatButtonModule, MatButtonToggleModule, MatIconModule, MatProgressBarModule, EstadoComponent],
  template: `
    <div class="titulo"><h2>Resultados de pacientes</h2>
      <mat-button-toggle-group [(ngModel)]="soloAlterados" (change)="cargar()">
        <mat-button-toggle [value]="true"><mat-icon>warning</mat-icon> Con valores alterados</mat-button-toggle>
        <mat-button-toggle [value]="false">Todos</mat-button-toggle>
      </mat-button-toggle-group>
      <button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Paciente</th><th>Examen</th><th>Solicitud</th><th>Solicitó</th><th>Validado</th><th>Estado</th></tr></thead>
      <tbody>
        @for (r of items(); track r.resultado_id) {
          <tr class="clic" [routerLink]="['/resultados', r.resultado_id]">
            <td>{{ r.paciente }}<br><small>CI {{ r.cedula }}</small></td><td>{{ r.examen }}</td>
            <td>{{ r.solicitud_codigo }}</td><td>{{ r.medico_solicitante ?? '—' }}</td>
            <td>{{ fh(r.fecha_validacion) }}</td><td><app-estado [valor]="r.estado" /></td>
          </tr>
        } @empty { <tr><td colspan="6" class="vacio">Sin resultados.</td></tr> }
      </tbody>
    </table>`,
})
export class ResultadosMedico {
  private api = inject(ApiService);
  protected soloAlterados = true;
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected fh = fechaHora;
  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    try {
      const xs = await this.api.items('/api/resultados', this.soloAlterados ? { fuera_rango: true } : {});
      this.items.set(xs.filter(r => ['PUBLICADO', 'CORREGIDO'].includes(r['estado'])));
    } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }
}

/** Tratamientos (todos) con filtro de estado. */
@Component({
  imports: [FormsModule, RouterLink, MatButtonModule, MatButtonToggleModule, MatIconModule, MatProgressBarModule, EstadoComponent],
  template: `
    <div class="titulo"><h2>Tratamientos</h2>
      <mat-button-toggle-group [(ngModel)]="estado" (change)="cargar()">
        <mat-button-toggle value="">Todos</mat-button-toggle>
        <mat-button-toggle value="ACTIVO">Activos</mat-button-toggle>
        <mat-button-toggle value="FINALIZADO">Finalizados</mat-button-toggle>
      </mat-button-toggle-group></div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Paciente</th><th>Diagnóstico</th><th>Médico</th><th>Inicio</th><th>Indicaciones</th><th>Última evolución</th><th>Estado</th></tr></thead>
      <tbody>
        @for (t of items(); track t.tratamiento_id) {
          <tr class="clic" [routerLink]="['/tratamientos', t.tratamiento_id]">
            <td>{{ t.paciente }}</td><td>{{ t.diagnostico }} @if (t.cie10) { <small>({{ t.cie10 }})</small> }</td>
            <td>{{ t.medico }}</td><td>{{ f(t.fecha_inicio) }}</td><td>{{ t.total_indicaciones }}</td>
            <td>{{ t.ultima_evolucion ?? '—' }}</td><td><app-estado [valor]="t.estado" /></td>
          </tr>
        } @empty { <tr><td colspan="7" class="vacio">Sin tratamientos.</td></tr> }
      </tbody>
    </table>`,
})
export class TratamientosMedico {
  private api = inject(ApiService);
  protected estado = '';
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected f = fecha;
  constructor() { this.cargar(); }
  async cargar() {
    this.cargando.set(true);
    try { this.items.set(await this.api.items('/api/tratamientos', { estado: this.estado })); } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }
}
