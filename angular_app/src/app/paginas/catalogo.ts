import { Component, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MAT_DIALOG_DATA, MatDialog, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { MatTooltipModule } from '@angular/material/tooltip';
import { Router, RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiError, ApiService, Json } from '../core/api.service';
import { DialogoTexto } from '../shared/dialogos';
import { dinero, fechaHora, num } from '../shared/formato';

const FORM = [FormsModule, MatFormFieldModule, MatInputModule, MatSelectModule];

// ------------------------------------------------------------------ listado del catálogo
@Component({
  imports: [...FORM, MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, MatTooltipModule, RouterLink],
  template: `
    <div class="titulo">
      <h2>Catálogo de exámenes</h2>
      <button mat-stroked-button (click)="nuevaCategoria()"><mat-icon>create_new_folder</mat-icon>Nueva categoría</button>
      <a mat-flat-button routerLink="/admin/catalogo/nuevo"><mat-icon>add</mat-icon>Nuevo examen</a>
    </div>
    <div class="filtros">
      <mat-form-field><mat-label>Buscar por nombre o código</mat-label><input matInput [(ngModel)]="buscar" (keyup.enter)="cargar()"></mat-form-field>
      <mat-form-field><mat-label>Categoría</mat-label>
        <mat-select [(ngModel)]="categoria" (selectionChange)="cargar()"><mat-option [value]="null">Todas</mat-option>
          @for (c of categorias(); track c.id) { <mat-option [value]="c.id">{{ c.nombre }} ({{ c.activos }}/{{ c.examenes }})</mat-option> }</mat-select></mat-form-field>
      <mat-form-field><mat-label>Estado</mat-label>
        <mat-select [(ngModel)]="activo" (selectionChange)="cargar()"><mat-option [value]="null">Todos</mat-option>
          <mat-option [value]="true">Activos</mat-option><mat-option [value]="false">Inactivos</mat-option></mat-select></mat-form-field>
      <button mat-stroked-button (click)="cargar()">Buscar</button>
    </div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Código</th><th>Examen</th><th>Categoría</th><th>Muestra</th><th>Precio</th><th>Entrega</th><th>Parámetros</th><th>Solicitado</th><th>Estado</th></tr></thead>
      <tbody>
        @for (e of items(); track e.id) {
          <tr class="clic" [routerLink]="['/admin/catalogo', e.id]">
            <td>{{ e.codigo }}</td><td>{{ e.nombre }} @if (e.requiere_ayuno) { <small>· ayuno</small> }</td><td>{{ e.categoria }}</td>
            <td>{{ e.tipo_muestra }}</td><td>{{ dinero(e.precio) }}</td><td>{{ e.tiempo_entrega_horas }} h</td>
            <td>{{ e.total_parametros }}</td><td>{{ e.veces_solicitado }}</td>
            <td><span [class]="e.activo ? 'estado verde' : 'estado rojo'">{{ e.activo ? 'ACTIVO' : 'INACTIVO' }}</span></td>
          </tr>
        } @empty { <tr><td colspan="9" class="vacio">Sin exámenes.</td></tr> }
      </tbody>
    </table>
    <p class="nota">Los cambios del catálogo se replican a Supabase (contingencia) y MongoDB mediante el outbox, y el portal Flutter
      muestra solo los exámenes activos.</p>`,
  styles: `.filtros { display: flex; gap: 12px; flex-wrap: wrap; align-items: center; } .nota { color: var(--mat-sys-on-surface-variant); font-size: 13px; }`,
})
export class Catalogo {
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  protected buscar = '';
  protected categoria: number | null = null;
  protected activo: boolean | null = null;
  protected items = signal<Json[]>([]);
  protected categorias = signal<Json[]>([]);
  protected cargando = signal(false);
  protected dinero = dinero;
  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    try {
      const [items, cats] = await Promise.all([
        this.api.get<Json[]>('/api/catalogo/examenes', { buscar: this.buscar, categoria_id: this.categoria, activo: this.activo }),
        this.api.get<Json[]>('/api/catalogo/categorias'),
      ]);
      this.items.set(items); this.categorias.set(cats);
    } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  async nuevaCategoria() {
    const nombre = await firstValueFrom(this.dialog.open(DialogoTexto, {
      data: { titulo: 'Nueva categoría', etiqueta: 'Nombre de la categoría', minimo: 3, lineas: 1 } }).afterClosed());
    if (!nombre) return;
    await this.api.ejecutar(() => this.api.post('/api/catalogo/categorias', { nombre }), 'Categoría creada');
    await this.cargar();
  }
}

// ------------------------------------------------------------------ parámetro (diálogo)
@Component({
  imports: [...FORM, MatDialogModule, MatButtonModule],
  template: `
    <h2 mat-dialog-title>{{ d.parametro ? 'Editar parámetro' : 'Nuevo parámetro' }}</h2>
    <mat-dialog-content class="cont">
      <div class="fila">
        <mat-form-field class="g"><mat-label>Nombre</mat-label><input matInput [(ngModel)]="f.nombre" maxlength="100"></mat-form-field>
        <mat-form-field><mat-label>Unidad</mat-label><input matInput [(ngModel)]="f.unidad" maxlength="30"></mat-form-field>
      </div>
      <div class="fila">
        <mat-form-field><mat-label>Valor mínimo</mat-label><input matInput type="number" [(ngModel)]="f.valor_min"></mat-form-field>
        <mat-form-field><mat-label>Valor máximo</mat-label><input matInput type="number" [(ngModel)]="f.valor_max"></mat-form-field>
        <mat-form-field><mat-label>Orden</mat-label><input matInput type="number" min="1" [(ngModel)]="f.orden"></mat-form-field>
      </div>
      <mat-form-field class="full"><mat-label>Referencia en texto (cualitativos, p. ej. "Negativo")</mat-label>
        <input matInput [(ngModel)]="f.referencia_texto" maxlength="150"></mat-form-field>
      @if (error()) { <p class="err">{{ error() }}</p> }
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button (click)="aceptar()">Guardar</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 560px; max-width: 100%; } .full { width: 100%; } .fila { display: flex; gap: 12px; } .fila > * { flex: 1; } .g { flex: 2; }
           .err { color: var(--mat-sys-error); }`,
})
export class DialogoParametro {
  protected d = inject<{ parametro?: Json }>(MAT_DIALOG_DATA);
  private ref = inject(MatDialogRef<DialogoParametro>);
  protected error = signal('');
  protected f: Json = { nombre: '', unidad: '', valor_min: null, valor_max: null, referencia_texto: '', orden: null, ...(this.d.parametro ?? {}) };

  aceptar() {
    const n = (v: unknown) => (v === '' || v === null || v === undefined ? null : Number(v));
    const c: Json = {
      nombre: String(this.f['nombre'] ?? '').trim(), unidad: String(this.f['unidad'] ?? '').trim() || null,
      valor_min: n(this.f['valor_min']), valor_max: n(this.f['valor_max']),
      referencia_texto: String(this.f['referencia_texto'] ?? '').trim() || null, orden: n(this.f['orden']),
    };
    if (!c['nombre']) return this.error.set('Ingrese el nombre del parámetro.');
    if (c['valor_min'] !== null && c['valor_max'] !== null && c['valor_min'] > c['valor_max']) return this.error.set('El mínimo no puede ser mayor que el máximo.');
    if (c['valor_min'] === null && c['valor_max'] === null && !c['referencia_texto']) return this.error.set('Indique un rango numérico o una referencia en texto.');
    this.ref.close(c);
  }
}

// ------------------------------------------------------------------ editor de examen
@Component({
  imports: [...FORM, MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, MatSlideToggleModule, MatCheckboxModule,
            MatTooltipModule, RouterLink],
  template: `
    <div class="titulo">
      <a mat-icon-button routerLink="/admin/catalogo"><mat-icon>arrow_back</mat-icon></a>
      <h2>{{ nuevo() ? 'Nuevo examen' : (f.nombre || 'Examen') }}</h2>
      @if (!nuevo()) { <button mat-icon-button (click)="cargar()" matTooltip="Recargar"><mat-icon>refresh</mat-icon></button> }
    </div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <mat-card><mat-card-content>
      <h3>Datos del examen</h3>
      <div class="fila">
        <mat-form-field><mat-label>Código</mat-label><input matInput [(ngModel)]="f.codigo" maxlength="20" (ngModelChange)="f.codigo = $event.toUpperCase()"></mat-form-field>
        <mat-form-field class="g"><mat-label>Nombre</mat-label><input matInput [(ngModel)]="f.nombre" maxlength="150"></mat-form-field>
        <mat-form-field><mat-label>Categoría</mat-label>
          <mat-select [(ngModel)]="f.categoria_id">@for (c of categorias(); track c.id) { <mat-option [value]="c.id">{{ c.nombre }}</mat-option> }</mat-select></mat-form-field>
      </div>
      <div class="fila">
        <mat-form-field><mat-label>Precio (USD)</mat-label><input matInput type="number" min="0" step="0.01" [(ngModel)]="f.precio"></mat-form-field>
        <mat-form-field><mat-label>Tipo de muestra</mat-label><input matInput [(ngModel)]="f.tipo_muestra" maxlength="50" placeholder="Sangre, Orina..."></mat-form-field>
        <mat-form-field><mat-label>Tiempo de entrega (horas)</mat-label><input matInput type="number" min="1" max="720" [(ngModel)]="f.tiempo_entrega_horas"></mat-form-field>
      </div>
      <mat-form-field class="full"><mat-label>Descripción</mat-label><textarea matInput rows="2" maxlength="500" [(ngModel)]="f.descripcion"></textarea></mat-form-field>
      <mat-form-field class="full"><mat-label>Preparación del paciente</mat-label><textarea matInput rows="2" maxlength="500" [(ngModel)]="f.preparacion"></textarea></mat-form-field>
      <div class="acciones">
        <mat-checkbox [(ngModel)]="f.requiere_ayuno">Requiere ayuno</mat-checkbox>
        <mat-slide-toggle [(ngModel)]="f.activo">Activo (visible en el portal del paciente)</mat-slide-toggle>
        <span class="espacio"></span>
        @if (!nuevo()) { <small>Actualizado {{ fh(f.updated_at) }} · solicitado {{ f.veces_solicitado }} veces</small> }
        <button mat-flat-button [disabled]="guardando()" (click)="guardar()"><mat-icon>save</mat-icon>{{ nuevo() ? 'Crear examen' : 'Guardar cambios' }}</button>
      </div>
    </mat-card-content></mat-card>

    @if (!nuevo()) {
      <mat-card><mat-card-content>
        <div class="titulo"><h3>Parámetros y rangos de referencia</h3>
          <button mat-stroked-button (click)="parametro()"><mat-icon>add</mat-icon>Agregar parámetro</button></div>
        <table class="tabla">
          <thead><tr><th>#</th><th>Parámetro</th><th>Unidad</th><th>Rango</th><th>Referencia texto</th><th>Resultados</th><th></th></tr></thead>
          <tbody>
            @for (p of parametros(); track p.id) {
              <tr><td>{{ p.orden }}</td><td>{{ p.nombre }}</td><td>{{ p.unidad ?? '' }}</td>
                <td>{{ p.valor_min !== null || p.valor_max !== null ? num(p.valor_min) + ' – ' + num(p.valor_max) : '—' }}</td>
                <td>{{ p.referencia_texto ?? '—' }}</td><td>{{ p.resultados }}</td>
                <td class="der">
                  <button mat-icon-button matTooltip="Editar" (click)="parametro(p)"><mat-icon>edit</mat-icon></button>
                  <button mat-icon-button [disabled]="p.resultados > 0" [matTooltip]="p.resultados > 0 ? 'Tiene resultados: no se puede eliminar' : 'Eliminar'" (click)="eliminar(p)"><mat-icon>delete</mat-icon></button>
                </td></tr>
            } @empty { <tr><td colspan="7" class="vacio">Sin parámetros: agregue al menos uno para poder registrar resultados.</td></tr> }
          </tbody>
        </table>
      </mat-card-content></mat-card>
    }`,
  styles: `mat-card { margin-bottom: 16px; } .full { width: 100%; } .fila { display: flex; gap: 12px; flex-wrap: wrap; } .fila > * { flex: 1; min-width: 180px; }
           .g { flex: 2; } .espacio { flex: 1; } .der { text-align: right; white-space: nowrap; }`,
})
export class ExamenEditor {
  readonly id = input.required<string>();
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  protected f: Json = { codigo: '', nombre: '', categoria_id: null, precio: null, tipo_muestra: '', tiempo_entrega_horas: 24,
                        descripcion: '', preparacion: '', requiere_ayuno: false, activo: true };
  protected categorias = signal<Json[]>([]);
  protected parametros = signal<Json[]>([]);
  protected cargando = signal(false);
  protected guardando = signal(false);
  private etag: string | null = null;
  protected fh = fechaHora; protected num = num;
  protected nuevo = () => this.id() === 'nuevo';

  ngOnInit() {
    this.api.get<Json[]>('/api/catalogo/categorias').then(c => this.categorias.set(c)).catch(e => this.api.fallo(e));
    if (!this.nuevo()) this.cargar();
  }

  private aplicar(datos: Json, etag: string | null) {
    const { parametros, ...resto } = datos;
    this.f = { ...resto, descripcion: resto['descripcion'] ?? '', preparacion: resto['preparacion'] ?? '' };
    this.parametros.set(parametros ?? []);
    this.etag = etag;
  }

  async cargar() {
    this.cargando.set(true);
    try { const r = await this.api.getEtag(`/api/catalogo/examenes/${this.id()}`); this.aplicar(r.datos, r.etag); }
    catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  private cuerpo(): Json {
    const t = (v: unknown) => String(v ?? '').trim() || null;
    return {
      codigo: String(this.f['codigo'] ?? '').trim(), nombre: String(this.f['nombre'] ?? '').trim(), categoria_id: this.f['categoria_id'],
      precio: Number(this.f['precio']), tipo_muestra: String(this.f['tipo_muestra'] ?? '').trim(),
      tiempo_entrega_horas: Number(this.f['tiempo_entrega_horas']), requiere_ayuno: !!this.f['requiere_ayuno'], activo: !!this.f['activo'],
      descripcion: t(this.f['descripcion']), preparacion: t(this.f['preparacion']),
    };
  }

  async guardar() {
    this.guardando.set(true);
    try {
      if (this.nuevo()) {
        const r = await this.api.enviarEtag('POST', '/api/catalogo/examenes', this.cuerpo());
        this.aplicar(r.datos, r.etag); // la ruta reutiliza este componente: solo cambia el input id
        this.api.ok('Examen creado. Agregue sus parámetros.');
        await this.router.navigate(['/admin/catalogo', r.datos['id']]);
      } else {
        const r = await this.api.enviarEtag('PUT', `/api/catalogo/examenes/${this.id()}`, this.cuerpo(), this.etag);
        this.aplicar(r.datos, r.etag);
        this.api.ok('Cambios guardados');
      }
    } catch (e) {
      this.api.fallo(e);
      if (e instanceof ApiError && e.conflictoConcurrencia) await this.cargar();
    }
    this.guardando.set(false);
  }

  async parametro(p?: Json) {
    const c = await firstValueFrom(this.dialog.open(DialogoParametro, { data: { parametro: p } }).afterClosed());
    if (!c) return;
    const ruta = `/api/catalogo/examenes/${this.id()}/parametros` + (p ? `/${p['id']}` : '');
    await this.api.ejecutar(async () => {
      const r = await this.api.enviarEtag(p ? 'PUT' : 'POST', ruta, c);
      this.aplicar(r.datos, r.etag);
    }, p ? 'Parámetro actualizado' : 'Parámetro agregado');
  }

  async eliminar(p: Json) {
    if (!confirm(`¿Eliminar el parámetro "${p['nombre']}"?`)) return;
    await this.api.ejecutar(async () => {
      const r = await this.api.enviarEtag('DELETE', `/api/catalogo/examenes/${this.id()}/parametros/${p['id']}`);
      this.aplicar(r.datos, r.etag);
    }, 'Parámetro eliminado');
  }
}
