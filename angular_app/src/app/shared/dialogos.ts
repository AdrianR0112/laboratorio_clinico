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
import { ApiError, ApiService, Json } from '../core/api.service';
import { dinero } from './formato';
import { TipoCampo } from './reglas-entrada';
import { SelectorCita } from './selector-cita';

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
            FormsModule, SelectorCita],
  template: `
    <h2 mat-dialog-title>Nueva solicitud · {{ d.pacienteNombre }}</h2>
    <mat-dialog-content class="cont">
      <app-selector-cita [pacienteId]="d.pacienteId" [(citaId)]="citaId" [bloqueado]="enviando()" />
      <mat-form-field class="full"><mat-label>Filtrar exámenes</mat-label><input appCampo="texto" [campoMax]="80" matInput [(ngModel)]="filtro"></mat-form-field>
      <div class="lista">
        @for (e of filtrados(); track e.id) {
          <mat-checkbox [checked]="sel.has(e.id)" (change)="alternar(e.id)">
            {{ e.nombre }} <small>({{ e.categoria }} · {{ dinero(e.precio) }})</small>
          </mat-checkbox>
        }
      </div>
      <div class="fila">
        <strong>{{ sel.size }} exámenes · {{ dinero(total()) }}</strong>
      </div>
      <mat-form-field class="full"><mat-label>Observaciones (opcional)</mat-label><input appCampo="texto" [campoMax]="500" matInput [(ngModel)]="obs"></mat-form-field>
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close [disabled]="enviando()">Cancelar</button>
      <button mat-flat-button [disabled]="!sel.size || enviando()" (click)="crear()">Crear solicitud</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 620px; max-width: 100%; } .full { width: 100%; } .lista { max-height: 320px; overflow: auto; display: flex; flex-direction: column; }
           .fila { display: flex; justify-content: flex-end; align-items: center; margin: 12px 0; }`,
})
export class DialogoSolicitud {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected d = inject<{ pacienteId: number; pacienteNombre: string }>(MAT_DIALOG_DATA);
  protected citaId: number | null = null;
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoSolicitud>);
  protected examenes = signal<Json[]>([]);
  protected sel = new Set<number>();
  protected filtro = '';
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
    this.enviando.set(true);
    this.ref.disableClose = true;
    let r: Json | null = null;
    await this.api.ejecutar(async () => {
      r = await this.api.post('/api/solicitudes', {
        examenes: [...this.sel], paciente_id: this.d.pacienteId,
        ...(this.citaId ? { cita_id: this.citaId } : {}), ...(this.obs.trim() ? { observaciones: this.obs.trim() } : {}),
      });
    }, 'Solicitud creada');
    this.enviando.set(false);
    this.ref.disableClose = false;
    if (r) this.ref.close(r);
  }
}

// ------------------------------------------------------------------ nuevo tratamiento
interface Indicacion { medicamento: string; dosis: string; frecuencia: string; duracion_dias: number | null; via: string; indicaciones: string; }

/** Registro de un tratamiento con sus medicamentos (mismo diseño que los diálogos de administración). */
@Component({
  imports: [CampoDirective, MatDialogModule, MatIconModule, FormsModule],
  template: `
    <div class="dialogo" [attr.aria-busy]="enviando()">
      <header class="dialogo-encabezado">
        <span class="dialogo-icono"><mat-icon aria-hidden="true">{{ edicion ? 'edit_note' : 'medication' }}</mat-icon></span>
        <div class="titulos">
          <p>{{ edicion ? 'EDITAR TRATAMIENTO' : 'NUEVO TRATAMIENTO' }}</p>
          <h2 id="titulo-tratamiento">{{ edicion ? 'Editar tratamiento' : 'Indicar tratamiento' }}</h2>
          <div class="contexto">
            <span class="paciente"><mat-icon aria-hidden="true">person</mat-icon>{{ d.pacienteNombre }}</span>
            @if (d.solicitudId) { <span class="origen"><mat-icon aria-hidden="true">science</mat-icon>A partir de un resultado de laboratorio</span> }
          </div>
        </div>
        <button type="button" class="cerrar" (click)="cerrar()" [disabled]="enviando()" aria-label="Cerrar"><mat-icon aria-hidden="true">close</mat-icon></button>
      </header>

      <div class="dialogo-cuerpo">
        <section class="bloque" aria-labelledby="titulo-diagnostico">
          <h3 id="titulo-diagnostico"><span class="paso">1</span>Diagnóstico</h3>
          <label class="campo">
            <span>Diagnóstico <em>*</em></span>
            <span class="caja"><input appCampo="texto" [campoMax]="300" [campoRequerido]="true" name="diagnostico" [(ngModel)]="diagnostico"
              placeholder="Ej.: Diabetes mellitus tipo 2 descompensada" autocomplete="off" [disabled]="enviando()"></span>
            <span class="ayuda">{{ diagnostico.length }}/300</span>
          </label>
          <div class="fila">
            <label class="campo">
              <span>Código CIE-10 <i>(opcional)</i></span>
              <span class="caja"><input appCampo="cie10" [campoMax]="6" name="cie10" [ngModel]="cie10" (ngModelChange)="cie10 = ($event ?? '').toUpperCase()"
                placeholder="E11.9" autocomplete="off" [spellcheck]="false" [disabled]="enviando()"></span>
              <span class="ayuda">Letra, dos números y hasta dos decimales.</span>
            </label>
            <label class="campo">
              <span>Fecha de fin <i>(opcional)</i></span>
              <span class="caja"><input appCampo="fecha" [campoMax]="10" [campoDesde]="minimoFin" type="date" name="fechaFin" [min]="minimoFin" [(ngModel)]="fechaFin" [disabled]="enviando()"></span>
              <span class="ayuda">Déjala vacía si el tratamiento no tiene fecha de término.</span>
            </label>
          </div>
          <label class="campo">
            <span>Plan terapéutico <i>(opcional)</i></span>
            <span class="caja area"><textarea appCampo="texto" [campoMax]="2000" [campoMultilinea]="true" rows="3" name="descripcion" [(ngModel)]="descripcion"
              placeholder="Recomendaciones generales, dieta, controles, exámenes de seguimiento…" [disabled]="enviando()"></textarea></span>
            <span class="ayuda">{{ descripcion.length }}/2000</span>
          </label>
        </section>

        <section class="bloque" aria-labelledby="titulo-medicamentos">
          <div class="bloque-titulo">
            <h3 id="titulo-medicamentos"><span class="paso">2</span>Medicamentos <span class="cuenta">{{ indicaciones.length }}</span></h3>
            <button type="button" class="boton secundario" (click)="agregar()" [disabled]="enviando() || indicaciones.length >= 30">
              <mat-icon aria-hidden="true">add</mat-icon>Agregar medicamento</button>
          </div>
          @for (i of indicaciones; track i; let n = $index) {
            <article class="medicamento" [attr.aria-label]="'Medicamento ' + (n + 1)">
              <div class="med-cabecera">
                <span class="numero">{{ n + 1 }}</span><strong>{{ i.medicamento.trim() || 'Nuevo medicamento' }}</strong>
                <button type="button" class="quitar" (click)="quitar(n)" [disabled]="enviando()" [attr.aria-label]="'Quitar medicamento ' + (n + 1)">
                  <mat-icon aria-hidden="true">delete_outline</mat-icon>Quitar</button>
              </div>
              <div class="med-campos">
                <label class="campo ancho">
                  <span>Medicamento <em>*</em></span>
                  <span class="caja"><input appCampo="texto" [campoMax]="150" [campoRequerido]="true" [name]="'med' + n" [(ngModel)]="i.medicamento"
                    placeholder="Ej.: Metformina 850 mg" autocomplete="off" [disabled]="enviando()"></span>
                </label>
                <label class="campo">
                  <span>Dosis <em>*</em></span>
                  <span class="caja"><input appCampo="texto" [campoMax]="60" [campoRequerido]="true" [name]="'dosis' + n" [(ngModel)]="i.dosis"
                    placeholder="1 tableta" autocomplete="off" [disabled]="enviando()"></span>
                </label>
                <label class="campo">
                  <span>Frecuencia <em>*</em></span>
                  <span class="caja"><input appCampo="texto" [campoMax]="60" [campoRequerido]="true" [name]="'frec' + n" [(ngModel)]="i.frecuencia"
                    placeholder="Cada 12 horas" autocomplete="off" [disabled]="enviando()"></span>
                </label>
                <label class="campo">
                  <span>Duración</span>
                  <span class="caja"><input appCampo="entero" [campoMax]="3" [campoMinimo]="1" [campoMaximo]="365" inputmode="numeric" type="text"
                    [name]="'dias' + n" [(ngModel)]="i.duracion_dias" placeholder="—" autocomplete="off" [disabled]="enviando()"><span class="sufijo">días</span></span>
                </label>
                <label class="campo">
                  <span>Vía</span>
                  <span class="caja"><select [name]="'via' + n" [(ngModel)]="i.via" [disabled]="enviando()">
                    @for (v of vias; track v.valor) { <option [value]="v.valor">{{ v.texto }}</option> }</select></span>
                </label>
                <label class="campo completo">
                  <span>Indicaciones para el paciente <i>(opcional)</i></span>
                  <span class="caja"><input appCampo="texto" [campoMax]="500" [name]="'ind' + n" [(ngModel)]="i.indicaciones"
                    placeholder="Ej.: Tomar después del desayuno y la cena" autocomplete="off" [disabled]="enviando()"></span>
                </label>
              </div>
            </article>
          } @empty {
            <div class="vacio"><mat-icon aria-hidden="true">vaccines</mat-icon>
              <div><strong>Sin medicamentos</strong><span>Puedes registrar el tratamiento solo con el plan, o agregar hasta 30 medicamentos.</span></div></div>
          }
        </section>
      </div>

      <footer class="dialogo-pie">
        @if (error()) { <p class="error" role="alert"><mat-icon aria-hidden="true">error_outline</mat-icon>{{ error() }}</p> }
        @else if (conflicto()) { <p class="error" role="alert"><mat-icon aria-hidden="true">sync_problem</mat-icon>Otro usuario modificó este tratamiento. Cierra y vuelve a abrirlo.</p> }
        @else if (edicion) { <p class="nota"><mat-icon aria-hidden="true">history</mat-icon>El cambio queda registrado en la auditoría y el paciente verá la versión actualizada.</p> }
        @else { <p class="nota"><mat-icon aria-hidden="true">mail_outline</mat-icon>El paciente recibirá un correo y verá el tratamiento en su portal.</p> }
        <div class="botones">
          <button type="button" class="boton secundario" (click)="cerrar()" [disabled]="enviando()">Cancelar</button>
          <button type="button" class="boton primario" (click)="guardar()" [disabled]="enviando() || conflicto()">
            <mat-icon aria-hidden="true">check</mat-icon>{{ enviando() ? 'Guardando…' : edicion ? 'Guardar cambios' : 'Registrar tratamiento' }}</button>
        </div>
      </footer>
    </div>`,
  styleUrl: './dialogo-tratamiento.scss',
})
export class DialogoTratamiento {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected d = inject<{ pacienteId: number; pacienteNombre: string; solicitudId?: number; tratamiento?: Json; etag?: string | null }>(MAT_DIALOG_DATA);
  /** Con un tratamiento: modo edición (PUT con If-Match). Sin él: registro nuevo. */
  protected edicion = !!this.d.tratamiento;
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoTratamiento>);
  protected vias = [
    { valor: 'ORAL', texto: 'Oral' }, { valor: 'INTRAVENOSA', texto: 'Intravenosa' },
    { valor: 'INTRAMUSCULAR', texto: 'Intramuscular' }, { valor: 'SUBCUTANEA', texto: 'Subcutánea' },
    { valor: 'TOPICA', texto: 'Tópica' }, { valor: 'INHALATORIA', texto: 'Inhalatoria' }, { valor: 'OTRA', texto: 'Otra' },
  ];
  protected diagnostico = ''; protected cie10 = ''; protected fechaFin = ''; protected descripcion = '';
  protected indicaciones: Indicacion[] = [];
  protected hoy = hoyEcuador();
  protected minimoFin = this.hoy;
  protected enviando = signal(false);
  protected error = signal('');
  protected conflicto = signal(false);
  private inicial = '';

  constructor() {
    this.ref.disableClose = true; // evita perder lo escrito con un clic fuera del diálogo
    const t = this.d.tratamiento;
    if (t) {
      this.diagnostico = t['diagnostico'] ?? '';
      this.cie10 = t['cie10'] ?? '';
      this.descripcion = t['descripcion'] ?? '';
      this.fechaFin = t['fecha_fin'] ? String(t['fecha_fin']).slice(0, 10) : '';
      this.minimoFin = t['fecha_inicio'] ? String(t['fecha_inicio']).slice(0, 10) : this.hoy;
      this.indicaciones = (t['indicaciones'] ?? []).map((i: Json) => ({
        medicamento: i['medicamento'] ?? '', dosis: i['dosis'] ?? '', frecuencia: i['frecuencia'] ?? '',
        duracion_dias: i['duracion_dias'] ?? null, via: i['via'] ?? 'ORAL', indicaciones: i['indicaciones'] ?? '',
      }));
    }
    this.inicial = this.instantanea();
  }

  private instantanea(): string {
    return JSON.stringify([this.diagnostico.trim(), this.cie10, this.fechaFin, this.descripcion.trim(), this.indicaciones]);
  }

  private nueva(): Indicacion { return { medicamento: '', dosis: '', frecuencia: '', duracion_dias: null, via: 'ORAL', indicaciones: '' }; }
  protected agregar() {
    if (this.indicaciones.length >= 30) return this.error.set('Máximo 30 medicamentos.');
    this.error.set('');
    this.indicaciones.push(this.nueva());
  }
  protected quitar(n: number) { this.indicaciones.splice(n, 1); this.error.set(''); }

  private hayCambios(): boolean { return this.instantanea() !== this.inicial; }
  protected cerrar() {
    if (this.enviando()) return;
    if (this.hayCambios() && !confirm('Hay datos sin guardar. ¿Quieres descartarlos y cerrar?')) return;
    this.ref.close();
  }

  protected async guardar() {
    if (this.enviando()) return;
    if (!validarCampos(this.campos)) return this.error.set('Revisa los campos marcados.');
    const validas = this.vias.map(v => v.valor);
    if (this.indicaciones.length > 30 || this.indicaciones.some(i => !validas.includes(i.via))) return this.error.set('Revisa los medicamentos y sus vías.');
    if (this.diagnostico.trim().length < 1) return this.error.set('Ingresa el diagnóstico.');
    if (this.cie10 && !/^[A-Z]\d{2}(\.\d{1,2})?$/.test(this.cie10)) return this.error.set('El código CIE-10 debe tener el formato E11 o E11.9.');
    if (this.fechaFin && this.fechaFin < this.minimoFin) {
      return this.error.set(this.edicion ? 'La fecha de fin no puede ser anterior al inicio del tratamiento.' : 'La fecha de fin no puede ser anterior a hoy.');
    }
    if (this.edicion && !this.hayCambios()) return this.error.set('No hay cambios para guardar.');
    if (this.indicaciones.some(i => !i.medicamento.trim() || !i.dosis.trim() || !i.frecuencia.trim())) {
      return this.error.set('Cada medicamento necesita nombre, dosis y frecuencia, o quítalo.');
    }
    this.error.set('');
    this.enviando.set(true);
    const datos: Json = {
      diagnostico: this.diagnostico.trim(),
      cie10: this.cie10 || null,
      descripcion: this.descripcion.trim() || null,
      fecha_fin: this.fechaFin || null,
      indicaciones: this.indicaciones.map(i => ({
        medicamento: i.medicamento.trim(), dosis: i.dosis.trim(), frecuencia: i.frecuencia.trim(), via: i.via,
        ...(i.duracion_dias ? { duracion_dias: Number(i.duracion_dias) } : {}),
        ...(i.indicaciones.trim() ? { indicaciones: i.indicaciones.trim() } : {}),
      })),
    };
    let r: Json | null = null;
    try {
      if (this.edicion) {
        r = (await this.api.enviarEtag('PUT', `/api/tratamientos/${this.d.tratamiento!['tratamiento_id']}`, datos, this.d.etag)).datos;
        this.api.ok('Tratamiento actualizado');
      } else {
        r = await this.api.post('/api/tratamientos', {
          ...datos, paciente_id: this.d.pacienteId, ...(this.d.solicitudId ? { solicitud_id: this.d.solicitudId } : {}),
        });
        this.api.ok('Tratamiento registrado y notificado al paciente');
      }
    } catch (e) {
      if (e instanceof ApiError && (e.conflictoConcurrencia || e.status === 428)) this.conflicto.set(true);
      else this.error.set(e instanceof Error ? e.message : 'No se pudo guardar el tratamiento.');
    }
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
