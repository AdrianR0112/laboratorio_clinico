import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatButtonToggleModule } from '@angular/material/button-toggle';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { ApiService, Json } from '../core/api.service';
import { dinero } from './formato';

// ------------------------------------------------------------------ texto simple
export interface DatosTexto { titulo: string; etiqueta: string; minimo?: number; lineas?: number; }

@Component({
  imports: [MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, FormsModule],
  template: `
    <h2 mat-dialog-title>{{ d.titulo }}</h2>
    <mat-dialog-content>
      <mat-form-field class="ancho">
        <mat-label>{{ d.etiqueta }}</mat-label>
        <textarea matInput [rows]="d.lineas ?? 3" [(ngModel)]="texto" cdkFocusInitial></textarea>
        @if (texto.trim().length < (d.minimo ?? 3)) { <mat-hint>Mínimo {{ d.minimo ?? 3 }} caracteres</mat-hint> }
      </mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="texto.trim().length < (d.minimo ?? 3)" [mat-dialog-close]="texto.trim()">Guardar</button>
    </mat-dialog-actions>`,
  styles: `.ancho { width: 440px; max-width: 100%; }`,
})
export class DialogoTexto {
  protected d = inject<DatosTexto>(MAT_DIALOG_DATA);
  protected texto = '';
}

// ------------------------------------------------------------------ confirmación
@Component({
  imports: [MatDialogModule, MatButtonModule],
  template: `
    <h2 mat-dialog-title>{{ d.titulo }}</h2>
    <mat-dialog-content>{{ d.mensaje }}</mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button [mat-dialog-close]="false">Cancelar</button>
      <button mat-flat-button [mat-dialog-close]="true">{{ d.accion ?? 'Confirmar' }}</button>
    </mat-dialog-actions>`,
})
export class DialogoConfirmar {
  protected d = inject<{ titulo: string; mensaje: string; accion?: string }>(MAT_DIALOG_DATA);
}

// ------------------------------------------------------------------ nueva solicitud de exámenes
@Component({
  imports: [MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatCheckboxModule,
            MatButtonToggleModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Nueva solicitud · {{ d.pacienteNombre }}</h2>
    <mat-dialog-content class="cont">
      <mat-form-field class="full"><mat-label>Filtrar exámenes</mat-label><input matInput [(ngModel)]="filtro"></mat-form-field>
      <div class="lista">
        @for (e of filtrados(); track e.id) {
          <mat-checkbox [checked]="sel.has(e.id)" (change)="alternar(e.id)">
            {{ e.nombre }} <small>({{ e.categoria }} · {{ dinero(e.precio) }})</small>
          </mat-checkbox>
        }
      </div>
      <div class="fila">
        <mat-button-toggle-group [(ngModel)]="prioridad">
          <mat-button-toggle value="NORMAL">Normal</mat-button-toggle>
          <mat-button-toggle value="URGENTE">Urgente</mat-button-toggle>
        </mat-button-toggle-group>
        <strong>{{ sel.size }} exámenes · {{ dinero(total()) }}</strong>
      </div>
      <mat-form-field class="full"><mat-label>Observaciones (opcional)</mat-label><input matInput [(ngModel)]="obs" maxlength="500"></mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="!sel.size || enviando()" (click)="crear()">Crear solicitud</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 620px; max-width: 100%; } .full { width: 100%; } .lista { max-height: 320px; overflow: auto; display: flex; flex-direction: column; }
           .fila { display: flex; justify-content: space-between; align-items: center; margin: 12px 0; }`,
})
export class DialogoSolicitud {
  protected d = inject<{ pacienteId: number; pacienteNombre: string; citaId?: number }>(MAT_DIALOG_DATA);
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoSolicitud>);
  protected examenes = signal<Json[]>([]);
  protected sel = new Set<number>();
  protected filtro = '';
  protected prioridad = 'NORMAL';
  protected obs = '';
  protected enviando = signal(false);
  protected dinero = dinero;
  private version = signal(0);

  constructor() { this.api.get<Json[]>('/api/publico/examenes').then(x => this.examenes.set(x)).catch(e => this.api.fallo(e)); }

  protected filtrados() {
    const f = this.filtro.toLowerCase();
    return this.examenes().filter(e => `${e['nombre']} ${e['categoria']}`.toLowerCase().includes(f));
  }
  protected total() { this.version(); return this.examenes().filter(e => this.sel.has(e['id'])).reduce((a, e) => a + Number(e['precio']), 0); }
  protected alternar(id: number) { this.sel.has(id) ? this.sel.delete(id) : this.sel.add(id); this.version.update(v => v + 1); }

  protected async crear() {
    this.enviando.set(true);
    let r: Json | null = null;
    await this.api.ejecutar(async () => {
      r = await this.api.post('/api/solicitudes', {
        examenes: [...this.sel], paciente_id: this.d.pacienteId, prioridad: this.prioridad,
        ...(this.d.citaId ? { cita_id: this.d.citaId } : {}), ...(this.obs.trim() ? { observaciones: this.obs.trim() } : {}),
      });
    }, 'Solicitud creada');
    this.enviando.set(false);
    if (r) this.ref.close(r);
  }
}

// ------------------------------------------------------------------ nuevo tratamiento
interface Indicacion { medicamento: string; dosis: string; frecuencia: string; duracion_dias: number | null; via: string; indicaciones: string; }

@Component({
  imports: [MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatSelectModule, MatIconModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Nuevo tratamiento · {{ d.pacienteNombre }}</h2>
    <mat-dialog-content class="cont">
      <mat-form-field class="full"><mat-label>Diagnóstico</mat-label><input matInput [(ngModel)]="diagnostico" maxlength="300" required></mat-form-field>
      <div class="fila">
        <mat-form-field><mat-label>CIE-10 (opcional)</mat-label><input matInput [(ngModel)]="cie10" placeholder="E11.9"></mat-form-field>
        <mat-form-field><mat-label>Fecha fin (opcional)</mat-label><input matInput type="date" [(ngModel)]="fechaFin"></mat-form-field>
      </div>
      <mat-form-field class="full"><mat-label>Descripción / plan</mat-label><textarea matInput rows="2" [(ngModel)]="descripcion"></textarea></mat-form-field>
      <div class="fila"><strong>Indicaciones</strong><button mat-button (click)="agregar()"><mat-icon>add</mat-icon>Agregar</button></div>
      @for (i of indicaciones; track $index) {
        <div class="ind">
          <mat-form-field><mat-label>Medicamento</mat-label><input matInput [(ngModel)]="i.medicamento"></mat-form-field>
          <mat-form-field><mat-label>Dosis</mat-label><input matInput [(ngModel)]="i.dosis"></mat-form-field>
          <mat-form-field><mat-label>Frecuencia</mat-label><input matInput [(ngModel)]="i.frecuencia"></mat-form-field>
          <mat-form-field class="corto"><mat-label>Días</mat-label><input matInput type="number" min="1" max="365" [(ngModel)]="i.duracion_dias"></mat-form-field>
          <mat-form-field class="corto"><mat-label>Vía</mat-label>
            <mat-select [(ngModel)]="i.via">@for (v of vias; track v) { <mat-option [value]="v">{{ v }}</mat-option> }</mat-select>
          </mat-form-field>
          <button mat-icon-button (click)="indicaciones.splice($index, 1)" [disabled]="indicaciones.length === 1"><mat-icon>delete</mat-icon></button>
        </div>
      }
      @if (error()) { <p class="error">{{ error() }}</p> }
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="enviando()" (click)="guardar()">Registrar tratamiento</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 820px; max-width: 100%; } .full { width: 100%; } .fila { display: flex; gap: 12px; align-items: center; justify-content: space-between; }
           .ind { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; } .corto { width: 110px; } .error { color: var(--mat-sys-error); }`,
})
export class DialogoTratamiento {
  protected d = inject<{ pacienteId: number; pacienteNombre: string; solicitudId?: number }>(MAT_DIALOG_DATA);
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoTratamiento>);
  protected vias = ['ORAL', 'INTRAVENOSA', 'INTRAMUSCULAR', 'SUBCUTANEA', 'TOPICA', 'INHALATORIA', 'OTRA'];
  protected diagnostico = ''; protected cie10 = ''; protected fechaFin = ''; protected descripcion = '';
  protected indicaciones: Indicacion[] = [this.nueva()];
  protected enviando = signal(false);
  protected error = signal('');

  private nueva(): Indicacion { return { medicamento: '', dosis: '', frecuencia: '', duracion_dias: null, via: 'ORAL', indicaciones: '' }; }
  protected agregar() { this.indicaciones.push(this.nueva()); }

  protected async guardar() {
    const ind = this.indicaciones.filter(i => i.medicamento.trim());
    if (this.diagnostico.trim().length < 1) return this.error.set('Ingrese el diagnóstico.');
    if (this.cie10 && !/^[A-Za-z]\d{2}(\.\d{1,2})?$/.test(this.cie10)) return this.error.set('CIE-10 con formato A00.0');
    if (ind.some(i => !i.dosis.trim() || !i.frecuencia.trim())) return this.error.set('Cada medicamento requiere dosis y frecuencia.');
    this.error.set('');
    this.enviando.set(true);
    let r: Json | null = null;
    await this.api.ejecutar(async () => {
      r = await this.api.post('/api/tratamientos', {
        paciente_id: this.d.pacienteId, diagnostico: this.diagnostico.trim(),
        ...(this.d.solicitudId ? { solicitud_id: this.d.solicitudId } : {}),
        ...(this.cie10 ? { cie10: this.cie10.toUpperCase() } : {}),
        ...(this.descripcion.trim() ? { descripcion: this.descripcion.trim() } : {}),
        ...(this.fechaFin ? { fecha_fin: this.fechaFin } : {}),
        indicaciones: ind.map(i => ({
          medicamento: i.medicamento.trim(), dosis: i.dosis.trim(), frecuencia: i.frecuencia.trim(), via: i.via,
          ...(i.duracion_dias ? { duracion_dias: Number(i.duracion_dias) } : {}),
          ...(i.indicaciones.trim() ? { indicaciones: i.indicaciones.trim() } : {}),
        })),
      });
    }, 'Tratamiento registrado y notificado al paciente');
    this.enviando.set(false);
    if (r) this.ref.close(r);
  }
}

// ------------------------------------------------------------------ seguimiento
@Component({
  imports: [MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatButtonToggleModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Registrar seguimiento</h2>
    <mat-dialog-content>
      <mat-button-toggle-group [(ngModel)]="evolucion">
        @for (e of ['MEJORA', 'ESTABLE', 'EMPEORA', 'ALTA']; track e) { <mat-button-toggle [value]="e">{{ e }}</mat-button-toggle> }
      </mat-button-toggle-group>
      @if (evolucion === 'ALTA') { <p>El alta finaliza el tratamiento.</p> }
      <mat-form-field class="full"><mat-label>Nota de evolución</mat-label><textarea matInput rows="3" [(ngModel)]="nota"></textarea></mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="nota.trim().length < 3" [mat-dialog-close]="{ nota: nota.trim(), evolucion }">Guardar</button>
    </mat-dialog-actions>`,
  styles: `.full { width: 440px; max-width: 100%; margin-top: 16px; }`,
})
export class DialogoSeguimiento {
  protected evolucion = 'ESTABLE';
  protected nota = '';
}
