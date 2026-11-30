import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from './campo.directive';
import { hoyEcuador } from './reglas-entrada';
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
import { TipoCampo } from './reglas-entrada';

// ------------------------------------------------------------------ texto simple
export interface DatosTexto { titulo: string; etiqueta: string; minimo?: number; maximo?: number; tipo?: TipoCampo; lineas?: number; }

@Component({
  imports: [CampoDirective, MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, FormsModule],
  template: `
    <h2 mat-dialog-title>{{ d.titulo }}</h2>
    <mat-dialog-content>
      <mat-form-field class="ancho">
        <mat-label>{{ d.etiqueta }}</mat-label>
        <textarea [appCampo]="d.tipo ?? 'texto'" [campoMax]="d.maximo ?? 300" [campoMin]="d.minimo ?? 3" [campoRequerido]="true" [campoMultilinea]="true" matInput [rows]="d.lineas ?? 3" [(ngModel)]="texto" cdkFocusInitial></textarea>
        @if (texto.trim().length < (d.minimo ?? 3)) { <mat-hint>Mínimo {{ d.minimo ?? 3 }} caracteres</mat-hint> }
      </mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="texto.trim().length < (d.minimo ?? 3)" (click)="guardarTexto()">Guardar</button>
    </mat-dialog-actions>`,
  styles: `.ancho { width: 440px; max-width: 100%; }`,
})
export class DialogoTexto {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected d = inject<DatosTexto>(MAT_DIALOG_DATA);
  protected texto = '';
  private ref = inject(MatDialogRef<DialogoTexto>);
  protected guardarTexto() { if (validarCampos(this.campos)) this.ref.close(this.texto.trim()); }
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
  imports: [CampoDirective, MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatCheckboxModule,
            MatButtonToggleModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Nueva solicitud · {{ d.pacienteNombre }}</h2>
    <mat-dialog-content class="cont">
      <mat-form-field class="full"><mat-label>Filtrar exámenes</mat-label><input appCampo="texto" [campoMax]="80" matInput [(ngModel)]="filtro"></mat-form-field>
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
      <mat-form-field class="full"><mat-label>Observaciones (opcional)</mat-label><input appCampo="texto" [campoMax]="500" matInput [(ngModel)]="obs"></mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="!sel.size || enviando()" (click)="crear()">Crear solicitud</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 620px; max-width: 100%; } .full { width: 100%; } .lista { max-height: 320px; overflow: auto; display: flex; flex-direction: column; }
           .fila { display: flex; justify-content: space-between; align-items: center; margin: 12px 0; }`,
})
export class DialogoSolicitud {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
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
  protected alternar(id: number) {
    if (!this.sel.has(id) && this.sel.size >= 20) { this.api.ok("Máximo 20 exámenes por solicitud."); return; } this.sel.has(id) ? this.sel.delete(id) : this.sel.add(id); this.version.update(v => v + 1); }

  protected async crear() {
    if (this.enviando() || !validarCampos(this.campos)) return;
    if (!this.sel.size || this.sel.size > 20 || [...this.sel].some(id => !this.examenes().some(e => e['id'] === id))) return this.api.ok('Selecciona entre 1 y 20 exámenes del catálogo.');
    if (!['NORMAL', 'URGENTE'].includes(this.prioridad)) return this.api.ok('Elige una prioridad válida.');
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
  imports: [CampoDirective, MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatSelectModule, MatIconModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Nuevo tratamiento · {{ d.pacienteNombre }}</h2>
    <mat-dialog-content class="cont">
      <mat-form-field class="full"><mat-label>Diagnóstico</mat-label><input appCampo="texto" [campoMax]="300" [campoRequerido]="true" matInput [(ngModel)]="diagnostico" required></mat-form-field>
      <div class="fila">
        <mat-form-field><mat-label>CIE-10 (opcional)</mat-label><input appCampo="cie10" [campoMax]="6" matInput [(ngModel)]="cie10" placeholder="E11.9"></mat-form-field>
        <mat-form-field><mat-label>Fecha fin (opcional)</mat-label><input appCampo="fecha" [campoMax]="10" [campoDesde]="hoy" matInput type="date" [(ngModel)]="fechaFin"></mat-form-field>
      </div>
      <mat-form-field class="full"><mat-label>Descripción / plan</mat-label><textarea appCampo="texto" [campoMax]="2000"  [campoMultilinea]="true" matInput rows="2" [(ngModel)]="descripcion"></textarea></mat-form-field>
      <div class="fila"><strong>Indicaciones</strong><button mat-button (click)="agregar()"><mat-icon>add</mat-icon>Agregar</button></div>
      @for (i of indicaciones; track $index) {
        <div class="ind">
          <mat-form-field><mat-label>Medicamento</mat-label><input appCampo="texto" [campoMax]="150" [campoRequerido]="true" matInput [(ngModel)]="i.medicamento"></mat-form-field>
          <mat-form-field><mat-label>Dosis</mat-label><input appCampo="texto" [campoMax]="60" [campoRequerido]="true" matInput [(ngModel)]="i.dosis"></mat-form-field>
          <mat-form-field><mat-label>Frecuencia</mat-label><input appCampo="texto" [campoMax]="60" [campoRequerido]="true" matInput [(ngModel)]="i.frecuencia"></mat-form-field>
          <mat-form-field class="corto"><mat-label>Días</mat-label><input appCampo="entero" [campoMax]="3" [campoMinimo]="1" [campoMaximo]="365" inputmode="numeric" matInput type="text" [(ngModel)]="i.duracion_dias"></mat-form-field>
          <mat-form-field class="corto"><mat-label>Vía</mat-label>
            <mat-select [(ngModel)]="i.via">@for (v of vias; track v) { <mat-option [value]="v">{{ v }}</mat-option> }</mat-select>
          </mat-form-field>
          <button mat-icon-button (click)="indicaciones.splice($index, 1)" ><mat-icon>delete</mat-icon></button>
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
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected d = inject<{ pacienteId: number; pacienteNombre: string; solicitudId?: number }>(MAT_DIALOG_DATA);
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoTratamiento>);
  protected vias = ['ORAL', 'INTRAVENOSA', 'INTRAMUSCULAR', 'SUBCUTANEA', 'TOPICA', 'INHALATORIA', 'OTRA'];
  protected diagnostico = ''; protected cie10 = ''; protected fechaFin = ''; protected descripcion = '';
  protected indicaciones: Indicacion[] = [];
  protected hoy = hoyEcuador();
  protected enviando = signal(false);
  protected error = signal('');

  private nueva(): Indicacion { return { medicamento: '', dosis: '', frecuencia: '', duracion_dias: null, via: 'ORAL', indicaciones: '' }; }
  protected agregar() { if (this.indicaciones.length < 30) this.indicaciones.push(this.nueva()); else this.error.set("Máximo 30 indicaciones."); }

  protected async guardar() {
    if (this.enviando() || !validarCampos(this.campos)) return;
    if (this.indicaciones.length > 30 || this.indicaciones.some(i => !this.vias.includes(i.via))) return this.error.set("Revisa las indicaciones y sus vías.");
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
  imports: [CampoDirective, MatDialogModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatButtonToggleModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Registrar seguimiento</h2>
    <mat-dialog-content>
      <mat-button-toggle-group [(ngModel)]="evolucion">
        @for (e of ['MEJORA', 'ESTABLE', 'EMPEORA', 'ALTA']; track e) { <mat-button-toggle [value]="e">{{ e }}</mat-button-toggle> }
      </mat-button-toggle-group>
      @if (evolucion === 'ALTA') { <p>El alta finaliza el tratamiento.</p> }
      <mat-form-field class="full"><mat-label>Nota de evolución</mat-label><textarea appCampo="texto" [campoMax]="2000" [campoRequerido]="true" [campoMin]="3" [campoMultilinea]="true" matInput rows="3" [(ngModel)]="nota"></textarea></mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="nota.trim().length < 3" (click)="guardarSeguimiento()">Guardar</button>
    </mat-dialog-actions>`,
  styles: `.full { width: 440px; max-width: 100%; margin-top: 16px; }`,
})
export class DialogoSeguimiento {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected evolucion = 'ESTABLE';
  protected nota = '';
  private ref = inject(MatDialogRef<DialogoSeguimiento>);
  protected guardarSeguimiento() {
    if (!validarCampos(this.campos) || !['MEJORA', 'ESTABLE', 'EMPEORA', 'ALTA'].includes(this.evolucion)) return;
    this.ref.close({ nota: this.nota.trim(), evolucion: this.evolucion });
  }
}
