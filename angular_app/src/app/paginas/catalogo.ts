import { ElementRef, QueryList, ViewChildren } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { Component, computed, inject, input, signal } from '@angular/core';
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
import { firstValueFrom, timeout } from 'rxjs';
import { API_BASE } from '../core/config';
import { ApiError, ApiService, Json } from '../core/api.service';
import { DialogoTexto } from '../shared/dialogos';
import { dinero, num } from '../shared/formato';

const FORM = [FormsModule, MatFormFieldModule, MatInputModule, MatSelectModule];

// ------------------------------------------------------------------ listado del catálogo
@Component({
  imports: [CampoDirective, FormsModule, MatIconModule, MatProgressBarModule, RouterLink],
  templateUrl: './catalogo.html',
  styleUrl: './gestion.scss',
})
export class Catalogo {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  protected buscar = '';
  protected categoria: number | null = null;
  protected activo: boolean | null = null;
  protected items = signal<Json[]>([]);
  protected categorias = signal<Json[]>([]);
  protected cargando = signal(false);
  protected dinero = dinero;
  protected error = signal('');
  protected activosConsulta = computed(() => this.items().filter(e => e['activo']).length);
  private consultaId = 0;

  protected limpiarFiltros(): void {
    this.buscar = '';
    this.categoria = null;
    this.activo = null;
    // Reflejar el restablecimiento antes de validar la nueva consulta.
    this.campos?.forEach(campo => campo.writeValue(''));
    void this.cargar();
  }
  constructor() { this.cargar(); }

  async cargar() {
    if (!validarCampos(this.campos)) return;
    const consulta = ++this.consultaId;
    this.cargando.set(true);
    this.error.set('');
    try {
      const [items, cats] = await Promise.all([
        this.api.get<Json[]>('/api/catalogo/examenes', { buscar: this.buscar, categoria_id: this.categoria, activo: this.activo }),
        this.api.get<Json[]>('/api/catalogo/categorias'),
      ]);
      if (consulta !== this.consultaId) return;
      this.items.set(items); this.categorias.set(cats);
    } catch (e) {
      if (consulta !== this.consultaId) return;
      this.error.set('No se pudo actualizar el catálogo. ' +
        (this.items().length ? 'Se muestra la última consulta completada.' : 'Inténtalo nuevamente.'));
      this.api.fallo(e);
    } finally {
      if (consulta === this.consultaId) this.cargando.set(false);
    }
  }

  async nuevaCategoria() {
    const nombre = await firstValueFrom(this.dialog.open(DialogoTexto, {
      data: { titulo: 'Nueva categoría', etiqueta: 'Nombre de la categoría', minimo: 3, maximo: 100, tipo: 'texto', lineas: 1 } }).afterClosed());
    if (!nombre) return;
    await this.api.ejecutar(() => this.api.post('/api/catalogo/categorias', { nombre }), 'Categoría creada');
    await this.cargar();
  }
}

// ------------------------------------------------------------------ parámetro (diálogo)
@Component({
  imports: [CampoDirective, ...FORM, MatDialogModule, MatButtonModule],
  template: `
    <h2 mat-dialog-title>{{ d.parametro ? 'Editar parámetro' : 'Nuevo parámetro' }}</h2>
    <mat-dialog-content class="cont">
      <div class="fila">
        <mat-form-field class="g"><mat-label>Nombre</mat-label><input appCampo="texto" [campoMax]="100" [campoRequerido]="true" matInput [(ngModel)]="f.nombre"></mat-form-field>
        <mat-form-field><mat-label>Unidad</mat-label><input appCampo="texto" [campoMax]="30" matInput [(ngModel)]="f.unidad"></mat-form-field>
      </div>
      <div class="fila">
        <mat-form-field><mat-label>Valor mínimo</mat-label><input appCampo="decimal" [campoMax]="14" [campoMinimo]="-99999999.9999" [campoMaximo]="99999999.9999" inputmode="decimal" matInput type="text" [(ngModel)]="f.valor_min"></mat-form-field>
        <mat-form-field><mat-label>Valor máximo</mat-label><input appCampo="decimal" [campoMax]="14" [campoMinimo]="-99999999.9999" [campoMaximo]="99999999.9999" inputmode="decimal" matInput type="text" [(ngModel)]="f.valor_max"></mat-form-field>
        <mat-form-field><mat-label>Orden</mat-label><input appCampo="entero" [campoMax]="3" [campoMinimo]="1" [campoMaximo]="999" inputmode="numeric" matInput type="text" [(ngModel)]="f.orden"></mat-form-field>
      </div>
      <mat-form-field class="full"><mat-label>Referencia en texto (cualitativos, p. ej. "Negativo")</mat-label>
        <input appCampo="texto" [campoMax]="150" matInput [(ngModel)]="f.referencia_texto"></mat-form-field>
      @if (error()) { <p class="err">{{ error() }}</p> }
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button (click)="aceptar()">Guardar</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 560px; max-width: 100%; } .full { width: 100%; } .fila { display: flex; gap: 12px; } .fila > * { flex: 1; } .conflicto { padding: 18px; margin-bottom: 16px; border: 1px solid #e8c98f; border-radius: 12px; background: #fff8eb; color: #5e461c; } .g { flex: 2; }
           .err { color: var(--mat-sys-error); }`,
})
export class DialogoParametro {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected d = inject<{ parametro?: Json }>(MAT_DIALOG_DATA);
  private ref = inject(MatDialogRef<DialogoParametro>);
  protected error = signal('');
  protected f: Json = { nombre: '', unidad: '', valor_min: null, valor_max: null, referencia_texto: '', orden: null, ...(this.d.parametro ?? {}) };

  aceptar() {
    if (!validarCampos(this.campos)) return;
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
  imports: [CampoDirective, ...FORM, MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, MatSlideToggleModule, MatCheckboxModule,
            MatTooltipModule, RouterLink],
  template: `
    <div class="titulo">
      <a mat-icon-button routerLink="/admin/catalogo"><mat-icon>arrow_back</mat-icon></a>
      <h2>{{ nuevo() ? 'Nuevo examen' : (f.nombre || 'Examen') }}</h2>
    </div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    @if (conflicto()) {
      <section class="conflicto" role="alert">
        <h3>Este examen cambió desde otra sesión</h3>
        <p>Tus cambios siguen en el formulario. Revísalos antes de cargar la versión actual. No se guardó de nuevo automáticamente.</p>
        @if (versionActual(); as actual) {
          <p><strong>Versión actual:</strong> {{ actual.nombre }} · Precio: {{ num(actual.precio) }} · {{ actual.activo ? 'Activo' : 'Inactivo' }}</p>
          <p>Muestra: {{ actual.tipo_muestra }} · Entrega: {{ actual.tiempo_entrega_horas }} horas</p>
          <p>Preparación: {{ actual.preparacion || 'Sin preparación registrada' }}</p>
        }
        <button mat-stroked-button (click)="cargar(true)" [disabled]="guardando() || cargando()">Descartar cambios y cargar versión actual</button>
      </section>
    }
    @if (pendiente(); as borrador) {
      <section class="conflicto">
        <h3>Borrador de parámetro sin guardar</h3>
        <p>{{ borrador.datos.nombre }} · {{ borrador.datos.unidad || 'Sin unidad' }}</p>
        <p>Rango: {{ borrador.datos.valor_min ?? '—' }} a {{ borrador.datos.valor_max ?? '—' }} · {{ borrador.datos.referencia_texto || 'Sin referencia de texto' }} · Orden: {{ borrador.datos.orden ?? 'Automático' }}</p>
        <button mat-stroked-button (click)="revisarPendiente()" [disabled]="bloqueado()">Revisar borrador</button>
      </section>
    }
    <mat-card><mat-card-content>
      <h3>Datos del examen</h3>
      <div class="fila">
        <mat-form-field><mat-label>Código</mat-label><input appCampo="codigo" [campoMax]="20" [campoRequerido]="true" matInput [disabled]="guardando() || cargando()" [(ngModel)]="f.codigo" (ngModelChange)="f.codigo = $event.toUpperCase()"></mat-form-field>
        <mat-form-field class="g"><mat-label>Nombre</mat-label><input appCampo="texto" [campoMax]="150" [campoRequerido]="true" matInput [disabled]="guardando() || cargando()" [(ngModel)]="f.nombre"></mat-form-field>
        <mat-form-field><mat-label>Categoría</mat-label>
          <mat-select [disabled]="guardando() || cargando()" [(ngModel)]="f.categoria_id">@for (c of categorias(); track c.id) { <mat-option [value]="c.id">{{ c.nombre }}</mat-option> }</mat-select></mat-form-field>
      </div>
      <div class="fila">
        <mat-form-field><mat-label>Precio (USD)</mat-label><input appCampo="decimal" [campoMax]="8" [campoRequerido]="true" [campoMinimo]="0" [campoMaximo]="99999" [campoDecimales]="2" inputmode="decimal" matInput [disabled]="guardando() || cargando()" type="text" [(ngModel)]="f.precio"></mat-form-field>
        <mat-form-field><mat-label>Tipo de muestra</mat-label><input appCampo="texto" [campoMax]="50" [campoRequerido]="true" matInput [disabled]="guardando() || cargando()" [(ngModel)]="f.tipo_muestra" placeholder="Sangre, Orina..."></mat-form-field>
        <mat-form-field><mat-label>Tiempo de entrega (horas)</mat-label><input appCampo="entero" [campoMax]="3" [campoRequerido]="true" [campoMinimo]="1" [campoMaximo]="720" inputmode="numeric" matInput [disabled]="guardando() || cargando()" type="text" [(ngModel)]="f.tiempo_entrega_horas"></mat-form-field>
      </div>
      <mat-form-field class="full"><mat-label>Descripción</mat-label><textarea appCampo="texto" [campoMax]="500"  [campoMultilinea]="true" matInput [disabled]="guardando() || cargando()" rows="2" [(ngModel)]="f.descripcion"></textarea></mat-form-field>
      <mat-form-field class="full"><mat-label>Preparación del paciente</mat-label><textarea appCampo="texto" [campoMax]="500"  [campoMultilinea]="true" matInput [disabled]="guardando() || cargando()" rows="2" [(ngModel)]="f.preparacion"></textarea></mat-form-field>
      <div class="acciones">
        <mat-checkbox [disabled]="guardando() || cargando()" [(ngModel)]="f.requiere_ayuno">Requiere ayuno</mat-checkbox>
        <mat-slide-toggle [disabled]="guardando() || cargando()" [(ngModel)]="f.activo">Activo (visible en el portal del paciente)</mat-slide-toggle>
        <span class="espacio"></span>
        @if (!nuevo()) { <small>Solicitado {{ f.veces_solicitado }} veces</small> }
        <button mat-flat-button [disabled]="bloqueado()" (click)="guardar()"><mat-icon>save</mat-icon>{{ nuevo() ? 'Crear examen' : 'Guardar cambios' }}</button>
      </div>
    </mat-card-content></mat-card>

    @if (!nuevo()) {
      <mat-card><mat-card-content>
        <div class="titulo"><h3>Parámetros y rangos de referencia</h3>
          <button mat-stroked-button [disabled]="bloqueado()" (click)="parametro()"><mat-icon>add</mat-icon>Agregar parámetro</button></div>
        <table class="tabla">
          <thead><tr><th>#</th><th>Parámetro</th><th>Unidad</th><th>Rango</th><th>Referencia texto</th><th>Resultados</th><th></th></tr></thead>
          <tbody>
            @for (p of parametros(); track p.id) {
              <tr><td>{{ p.orden }}</td><td>{{ p.nombre }}</td><td>{{ p.unidad ?? '' }}</td>
                <td>{{ p.valor_min !== null || p.valor_max !== null ? num(p.valor_min) + ' – ' + num(p.valor_max) : '—' }}</td>
                <td>{{ p.referencia_texto ?? '—' }}</td><td>{{ p.resultados }}</td>
                <td class="der">
                  <button mat-icon-button matTooltip="Editar" [disabled]="bloqueado()" (click)="parametro(p)"><mat-icon>edit</mat-icon></button>
                  <button mat-icon-button [disabled]="bloqueado() || p.resultados > 0" [matTooltip]="p.resultados > 0 ? 'Tiene resultados: no se puede eliminar' : 'Eliminar'" (click)="eliminar(p)"><mat-icon>delete</mat-icon></button>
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
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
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
  protected conflicto = signal(false);
  protected versionActual = signal<Json | null>(null);
  protected pendiente = signal<{ id: number | null; datos: Json } | null>(null);
  private etag: string | null = null;
  private base: Json = { ...this.f };
  private readonly http = inject(HttpClient);
  private readonly elemento = inject(ElementRef<HTMLElement>);
  private temporizador?: ReturnType<typeof setInterval>;
  private destruido = false;
  private consultando = false;
  private secuencia = 0;
  private readonly alVolver = () => { void this.actualizarAutomaticamente(); };
  protected bloqueado = () => this.guardando() || this.cargando() || this.conflicto() || (!this.nuevo() && !this.etag);
  protected num = num;
  protected nuevo = () => this.id() === 'nuevo';

  ngOnInit() {
    this.api.get<Json[]>('/api/catalogo/categorias').then(c => this.categorias.set(c)).catch(e => this.api.fallo(e));
    if (!this.nuevo()) void this.cargar();
    this.temporizador = setInterval(this.alVolver, 5_000);
    document.addEventListener('visibilitychange', this.alVolver);
    window.addEventListener('focus', this.alVolver);
    window.addEventListener('online', this.alVolver);
  }
  ngOnDestroy() {
    this.destruido = true;
    this.secuencia++;
    clearInterval(this.temporizador);
    document.removeEventListener('visibilitychange', this.alVolver);
    window.removeEventListener('focus', this.alVolver);
    window.removeEventListener('online', this.alVolver);
  }
  private firma(datos: Json): string {
    // Comparar sin convertir ni recortar: conservar incluso entradas incompletas.
    return JSON.stringify(Object.keys(this.cuerpo()).map(k => String(datos[k] ?? '')));
  }
  private puedeActualizar(): boolean {
    const activo = document.activeElement;
    const escribiendo = !!activo && this.elemento.nativeElement.contains(activo)
      && activo.matches('input, textarea, select, [role="combobox"], [contenteditable="true"]');
    return !this.destruido && !this.nuevo() && !document.hidden && navigator.onLine
      && !this.cargando() && !this.guardando() && !this.conflicto() && !this.pendiente()
      && !escribiendo && this.firma(this.f) === this.firma(this.base);
  }
  private async actualizarAutomaticamente(): Promise<void> {
    if (this.consultando || !this.puedeActualizar()) return;
    const id = this.id();
    const secuencia = this.secuencia;
    const version = this.etag;
    this.consultando = true;
    try {
      const r = await firstValueFrom(this.http.get<Json>(
        `${API_BASE}/api/catalogo/examenes/${id}`, { observe: 'response' },
      ).pipe(timeout(15_000)));
      // Ignorar respuestas anteriores a una edición, guardado o navegación.
      if (!r.body || id !== this.id() || secuencia !== this.secuencia
          || version !== this.etag || !this.puedeActualizar()) return;
      this.aplicar(r.body, r.headers.get('ETag'));
    } catch {
      // Conservar la última lectura y reintentar sin avisos en el siguiente ciclo.
    } finally {
      this.consultando = false;
    }
  }
  private aplicar(datos: Json, etag: string | null) {
    this.secuencia++;
    const { parametros, ...resto } = datos;
    this.f = { ...resto, descripcion: resto['descripcion'] ?? '', preparacion: resto['preparacion'] ?? '' };
    this.parametros.set(parametros ?? []);
    this.etag = etag;
    this.base = { ...resto };
    this.conflicto.set(false);
    this.versionActual.set(null);
  }
  async cargar(descartar = false) {
    if (this.guardando() || this.cargando()) return;
    if (descartar && !confirm('¿Descartar los cambios del formulario principal y cargar la versión actual? El borrador de parámetro se conservará.')) return;
    const id = this.id();
    const secuencia = ++this.secuencia;
    this.cargando.set(true);
    try {
      const r = await this.api.getEtag(`/api/catalogo/examenes/${id}`);
      if (!this.destruido && secuencia === this.secuencia && id === this.id()) this.aplicar(r.datos, r.etag);
    } catch (e) { if (!this.destruido && id === this.id()) this.api.fallo(e); }
    finally { if (!this.destruido) this.cargando.set(false); }
  }
  private cuerpo(datos: Json = this.f): Json {
    const t = (v: unknown) => String(v ?? '').trim() || null;
    return {
      codigo: String(datos['codigo'] ?? '').trim(), nombre: String(datos['nombre'] ?? '').trim(), categoria_id: datos['categoria_id'],
      precio: Number(datos['precio']), tipo_muestra: String(datos['tipo_muestra'] ?? '').trim(),
      tiempo_entrega_horas: Number(datos['tiempo_entrega_horas']), requiere_ayuno: !!datos['requiere_ayuno'], activo: !!datos['activo'],
      descripcion: t(datos['descripcion']), preparacion: t(datos['preparacion']),
    };
  }
  private async fallo(e: unknown): Promise<void> {
    this.api.fallo(e);
    if (e instanceof ApiError && (e.conflictoConcurrencia || e.status === 428)) {
      this.conflicto.set(true);
      try {
        const actual = await this.api.getEtag(`/api/catalogo/examenes/${this.id()}`);
        // Solo una vista de comparación; NO sustituir el ETag del borrador ni reenviar.
        this.versionActual.set(actual.datos);
      } catch { this.versionActual.set(null); }
    }
  }
  async guardar() {
    if (this.bloqueado() || !validarCampos(this.campos)) return;
    if (!this.categorias().some(c => Number(c['id']) === Number(this.f['categoria_id']))) return this.api.ok('Selecciona una categoría válida.');
    this.secuencia++;
    this.guardando.set(true);
    try {
      if (this.nuevo()) {
        const r = await this.api.enviarEtag('POST', '/api/catalogo/examenes', this.cuerpo());
        this.aplicar(r.datos, r.etag);
        this.api.ok('Examen creado. Agregue sus parámetros.');
        await this.router.navigate(['/admin/catalogo', r.datos['id']]);
      } else {
        const r = await this.api.enviarEtag('PUT', `/api/catalogo/examenes/${this.id()}`, this.cuerpo(), this.etag);
        this.aplicar(r.datos, r.etag);
        this.api.ok('Cambios guardados');
      }
    } catch (e) { await this.fallo(e); }
    finally { this.guardando.set(false); }
  }
  private aplicarParametros(datos: Json, etag: string | null): void {
    this.secuencia++;
    this.parametros.set(datos['parametros'] ?? []);
    if (JSON.stringify(this.cuerpo(datos)) !== JSON.stringify(this.cuerpo(this.base))) {
      // Otra sesión pudo cambiar el examen entre nuestro COMMIT y el GET de respuesta.
      this.conflicto.set(true);
      this.versionActual.set(datos);
      return;
    }
    this.etag = etag;
    this.base = { ...datos };
    this.f['updated_at'] = datos['updated_at'];
    // Mantener los datos aún no guardados del formulario principal.
  }
  async parametro(p?: Json, borrador?: Json) {
    if (this.bloqueado()) return;
    this.secuencia++;
    this.guardando.set(true);
    const version = this.etag;
    try {
      const c = await firstValueFrom(this.dialog.open(DialogoParametro, {
        data: { parametro: borrador ?? p },
      }).afterClosed());
      if (!c) return;
      this.pendiente.set({ id: p ? Number(p['id']) : null, datos: { ...c } });
      const ruta = `/api/catalogo/examenes/${this.id()}/parametros` + (p ? `/${p['id']}` : '');
      const r = await this.api.enviarEtag(p ? 'PUT' : 'POST', ruta, c, version);
      this.aplicarParametros(r.datos, r.etag);
      this.pendiente.set(null);
      this.api.ok(p ? 'Parámetro actualizado' : 'Parámetro agregado');
    } catch (e) { await this.fallo(e); }
    finally { this.guardando.set(false); }
  }
  async revisarPendiente() {
    const borrador = this.pendiente();
    if (!borrador || this.bloqueado()) return;
    const p = borrador.id === null ? undefined : this.parametros().find(x => Number(x['id']) === borrador.id);
    if (borrador.id !== null && !p) {
      this.api.ok('Ese parámetro fue eliminado. El borrador sigue visible para que puedas revisar sus datos.');
      return;
    }
    await this.parametro(p, borrador.datos);
  }
  async eliminar(p: Json) {
    if (this.bloqueado()) return;
    if (!confirm(`¿Eliminar el parámetro "${p['nombre']}"?`)) return;
    this.secuencia++;
    this.guardando.set(true);
    try {
      const r = await this.api.enviarEtag('DELETE', `/api/catalogo/examenes/${this.id()}/parametros/${p['id']}`, undefined, this.etag);
      this.aplicarParametros(r.datos, r.etag);
      this.api.ok('Parámetro eliminado');
    } catch (e) { await this.fallo(e); }
    finally { this.guardando.set(false); }
  }
}

