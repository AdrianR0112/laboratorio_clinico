import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatButtonModule } from '@angular/material/button';
import { ApiError, ApiService, ConEtag, Json } from '../core/api.service';
import { fecha, hora } from './formato';

@Component({
  imports: [FormsModule, MatDialogModule, MatButtonModule],
  template: `
    <h2 mat-dialog-title>Asignar médico</h2>
    <mat-dialog-content>
      <p>{{ d.datos.paciente }} · {{ f(d.datos.fecha) }} {{ h(d.datos.hora_inicio) }}</p>
      <label>Médico tratante
        <select [(ngModel)]="medicoId" [disabled]="cargando() || enviando()">
          <option [ngValue]="null">Seleccione un médico</option>
          @for (m of medicos(); track m.medico_id) { <option [ngValue]="m.medico_id">{{ m.medico }} · {{ m.especialidad }}</option> }
        </select>
      </label>
      <p>Se conserva la fecha y la hora. El médico debe tener ese horario disponible.</p>
      @if (error()) { <p role="alert">{{ error() }}</p> }
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button [disabled]="enviando()" (click)="ref.close()">Cancelar</button>
      <button mat-flat-button [disabled]="cargando() || enviando() || conflicto() || !medicoId || medicoId === d.datos.medico_id" (click)="guardar()">Asignar</button>
    </mat-dialog-actions>`,
  styles: `label { display:grid; gap:8px; font-weight:600; } select { padding:12px; border:1px solid #aab7c4; border-radius:8px; width:100%; background:white; font:inherit; }`,
})
export class DialogoAsignarMedico {
  protected d = inject<ConEtag>(MAT_DIALOG_DATA);
  protected ref = inject(MatDialogRef<DialogoAsignarMedico>);
  private api = inject(ApiService);
  protected medicoId: number | null = this.d.datos['medico_id'] ?? null;
  protected medicos = signal<Json[]>([]);
  protected cargando = signal(true);
  protected enviando = signal(false);
  protected conflicto = signal(false);
  protected error = signal('');
  protected f = fecha; protected h = hora;
  constructor() {
    this.api.get<Json[]>('/api/citas/medicos').then(x => this.medicos.set(x))
      .catch(() => this.error.set('No se pudieron cargar los médicos. Cierra y vuelve a abrir.'))
      .finally(() => this.cargando.set(false));
  }
  protected async guardar() {
    if (!this.medicoId || this.enviando() || this.conflicto()) return;
    this.enviando.set(true); this.error.set(''); this.ref.disableClose = true;
    try {
      await this.api.enviarEtag('PUT', `/api/citas/${this.d.datos['cita_id']}/medico`, { medico_id: this.medicoId }, this.d.etag);
      this.api.ok('Médico asignado'); this.ref.close(true);
    } catch (e) {
      this.error.set(e instanceof Error ? e.message : 'No se pudo asignar el médico.');
      if (e instanceof ApiError && e.codigo === 50020) this.conflicto.set(true);
    } finally { this.enviando.set(false); this.ref.disableClose = false; }
  }
}
