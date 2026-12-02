import { Component, inject, signal } from '@angular/core';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatButtonModule } from '@angular/material/button';
import { ApiError, ApiService, Json } from '../core/api.service';
import { SelectorCita } from './selector-cita';

@Component({
  imports: [MatDialogModule, MatButtonModule, SelectorCita],
  template: `
    <h2 mat-dialog-title>Cita de la solicitud {{ s.codigo }}</h2>
    <mat-dialog-content>
      <p>{{ s.paciente }}</p>
      <app-selector-cita [pacienteId]="s.paciente_id" [actual]="s.cita" [(citaId)]="citaId" [bloqueado]="enviando()" />
      @if (error()) { <p role="alert">{{ error() }}</p> }
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button [disabled]="enviando()" (click)="ref.close()">Cancelar</button>
      <button mat-flat-button [disabled]="enviando() || citaId === anterior || conflicto()" (click)="guardar()">Guardar vínculo</button>
    </mat-dialog-actions>`,
})
export class DialogoVinculoCita {
  protected s = inject<Json>(MAT_DIALOG_DATA);
  protected ref = inject(MatDialogRef<DialogoVinculoCita>);
  private api = inject(ApiService);
  protected anterior: number | null = this.s['cita']?.['cita_id'] ?? null;
  protected citaId = this.anterior;
  protected enviando = signal(false);
  protected conflicto = signal(false);
  protected error = signal('');

  protected async guardar() {
    if (this.enviando() || this.conflicto() || this.citaId === this.anterior) return;
    this.enviando.set(true); this.error.set(''); this.ref.disableClose = true;
    try {
      const s = await this.api.put(`/api/solicitudes/${this.s['solicitud_id']}/cita`, {
        cita_id: this.citaId, cita_anterior_id: this.anterior,
      });
      this.api.ok('Vínculo actualizado'); this.ref.close(s);
    } catch (e) {
      this.error.set(e instanceof Error ? e.message : 'No se pudo guardar el vínculo.');
      if (e instanceof ApiError && e.status === 409) {
        this.conflicto.set(true);
        this.error.update(x => x + ' Cierra y vuelve a abrir para consultar los datos actuales.');
      }
    } finally { this.enviando.set(false); this.ref.disableClose = false; }
  }
}
