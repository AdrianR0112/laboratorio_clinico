import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatButtonToggleModule } from '@angular/material/button-toggle';
import { MatCardModule } from '@angular/material/card';
import { MAT_DIALOG_DATA, MatDialog, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { MatTabsModule } from '@angular/material/tabs';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json, Pagina } from '../core/api.service';
import { EstadoComponent } from '../shared/componentes';
import { dinero, fechaHora, hoyIso } from '../shared/formato';

const BASE = [MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, EstadoComponent];

// ------------------------------------------------------------------ tablero
@Component({
  imports: [...BASE],
  template: `
    <div class="titulo"><h2>Tablero</h2><button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    @if (!d()) { <mat-progress-bar mode="indeterminate" /> }
    @if (d(); as d) {
      <div class="kpis">
        @for (k of kpis; track k[0]) {
          <mat-card class="kpi"><mat-card-content><div class="v">{{ k[2] ? dinero(d[k[0]]) : d[k[0]] }}</div><div class="e">{{ k[1] }}</div></mat-card-content></mat-card>
        }
      </div>
      <div class="col">
        <mat-card><mat-card-content><h3>Ingresos por método</h3>
          <table class="tabla"><tbody>@for (x of d.ingresos_por_metodo; track x.metodo) { <tr><td>{{ x.metodo }}</td><td>{{ x.pagos }} pagos</td><td>{{ dinero(x.total) }}</td></tr> }</tbody></table>
        </mat-card-content></mat-card>
        <mat-card><mat-card-content><h3>Citas por estado</h3>
          <table class="tabla"><tbody>@for (x of d.citas_por_estado; track x.estado) { <tr><td><app-estado [valor]="x.estado" /></td><td>{{ x.total }}</td></tr> }</tbody></table>
        </mat-card-content></mat-card>
        <mat-card><mat-card-content><h3>Exámenes más solicitados</h3>
          <table class="tabla"><tbody>@for (x of d.examenes_top; track x.nombre) { <tr><td>{{ x.nombre }}</td><td>{{ x.veces }}</td></tr> }</tbody></table>
        </mat-card-content></mat-card>
      </div>
    }`,
  styles: `.kpis { display: grid; grid-template-columns: repeat(auto-fill, minmax(190px, 1fr)); gap: 12px; margin-bottom: 16px; }
           .v { font-size: 26px; font-weight: 600; } .e { color: var(--mat-sys-on-surface-variant); }
           .col { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 12px; }`,
})
export class Tablero {
  private api = inject(ApiService);
  protected d = signal<Json | null>(null);
  protected dinero = dinero;
  protected kpis: [string, string, boolean][] = [
    ['pacientes_activos', 'Pacientes activos', false], ['citas_hoy', 'Citas hoy', false],
    ['citas_pendientes', 'Citas pendientes', false], ['solicitudes_en_proceso', 'Solicitudes en proceso', false],
    ['resultados_por_validar', 'Resultados por validar', false], ['resultados_publicados', 'Resultados publicados', false],
    ['ingresos_totales', 'Ingresos (sandbox)', true], ['pagos_fallidos', 'Pagos rechazados/expirados', false],
    ['tratamientos_activos', 'Tratamientos activos', false], ['eventos_sin_replicar', 'Eventos sin replicar', false],
  ];
  constructor() { this.cargar(); }
  async cargar() { try { this.d.set(await this.api.get('/api/admin/dashboard')); } catch (e) { this.api.fallo(e); } }
}

// ------------------------------------------------------------------ usuarios
@Component({
  imports: [MatDialogModule, MatFormFieldModule, MatInputModule, MatSelectModule, MatButtonModule, FormsModule],
  template: `
    <h2 mat-dialog-title>Nuevo personal</h2>
    <mat-dialog-content class="cont">
      <mat-form-field class="full"><mat-label>Rol</mat-label>
        <mat-select [(ngModel)]="f.rol"><mat-option value="MEDICO">Médico</mat-option><mat-option value="LABORATORISTA">Laboratorista</mat-option><mat-option value="ADMIN">Administrador</mat-option></mat-select></mat-form-field>
      <div class="fila">
        <mat-form-field><mat-label>Nombres</mat-label><input matInput [(ngModel)]="f.nombres"></mat-form-field>
        <mat-form-field><mat-label>Apellidos</mat-label><input matInput [(ngModel)]="f.apellidos"></mat-form-field>
      </div>
      <div class="fila">
        <mat-form-field><mat-label>Cédula</mat-label><input matInput [(ngModel)]="f.cedula" maxlength="10"></mat-form-field>
        <mat-form-field><mat-label>Teléfono</mat-label><input matInput [(ngModel)]="f.telefono"></mat-form-field>
      </div>
      <div class="fila">
        <mat-form-field><mat-label>Correo</mat-label><input matInput type="email" [(ngModel)]="f.email"></mat-form-field>
        <mat-form-field><mat-label>Contraseña inicial</mat-label><input matInput type="password" [(ngModel)]="f.password"></mat-form-field>
      </div>
      @if (f.rol === 'MEDICO') {
        <mat-form-field class="full"><mat-label>Especialidad</mat-label>
          <mat-select [(ngModel)]="f.especialidad_id">@for (e of d.especialidades; track e.id) { <mat-option [value]="e.id">{{ e.nombre }}</mat-option> }</mat-select></mat-form-field>
      }
      @if (f.rol !== 'ADMIN') {
        <div class="fila">
          <mat-form-field><mat-label>Registro profesional</mat-label><input matInput [(ngModel)]="f.registro_profesional"></mat-form-field>
          @if (f.rol === 'LABORATORISTA') { <mat-form-field><mat-label>Área</mat-label><input matInput [(ngModel)]="f.area"></mat-form-field> }
        </div>
      }
    </mat-dialog-content>
    <mat-dialog-actions align="end">
      <button mat-button mat-dialog-close>Cancelar</button>
      <button mat-flat-button [disabled]="enviando()" (click)="crear()">Crear</button>
    </mat-dialog-actions>`,
  styles: `.cont { width: 560px; max-width: 100%; } .full { width: 100%; } .fila { display: flex; gap: 12px; } .fila > * { flex: 1; }`,
})
export class DialogoPersonal {
  protected d = inject<{ especialidades: Json[] }>(MAT_DIALOG_DATA);
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoPersonal>);
  protected enviando = signal(false);
  protected f: Json = { rol: 'MEDICO', nombres: '', apellidos: '', cedula: '', telefono: '', email: '', password: '',
                        especialidad_id: null, registro_profesional: '', area: '' };

  async crear() {
    this.enviando.set(true);
    const cuerpo: Json = {};
    for (const [k, v] of Object.entries(this.f)) if (v !== '' && v !== null) cuerpo[k] = v;
    const ok = await this.api.ejecutar(() => this.api.post('/api/usuarios/personal', cuerpo), 'Personal creado');
    this.enviando.set(false);
    if (ok) this.ref.close(true);
  }
}

@Component({
  imports: [MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, FormsModule, MatFormFieldModule, MatInputModule, MatSelectModule, MatSlideToggleModule],
  template: `
    <div class="titulo"><h2>Usuarios y roles</h2><button mat-flat-button (click)="nuevo()"><mat-icon>person_add</mat-icon>Nuevo personal</button></div>
    <div class="filtros">
      <mat-form-field><mat-label>Buscar</mat-label><input matInput [(ngModel)]="buscar" (keyup.enter)="cargar()"></mat-form-field>
      <mat-form-field><mat-label>Rol</mat-label>
        <mat-select [(ngModel)]="rol" (selectionChange)="cargar()"><mat-option value="">Todos</mat-option>
          @for (r of roles; track r) { <mat-option [value]="r">{{ r }}</mat-option> }</mat-select></mat-form-field>
      <button mat-stroked-button (click)="cargar()">Buscar</button>
    </div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Usuario</th><th>Correo</th><th>Roles</th><th>Último acceso</th><th>Activo</th><th>Agregar rol</th></tr></thead>
      <tbody>
        @for (u of items(); track u.usuario_id) {
          <tr>
            <td>{{ u.nombre_completo }}</td><td>{{ u.email }}</td>
            <td>@for (r of (u.roles ?? '').split(','); track r) { @if (r) { <span class="estado azul rolchip" (click)="quitarRol(u, r)" title="Clic para quitar">{{ r }} ✕</span> } }</td>
            <td>{{ fh(u.ultimo_acceso) }}</td>
            <td><mat-slide-toggle [checked]="u.activo" (change)="activo(u, $event.checked)" /></td>
            <td><mat-select placeholder="Rol" (selectionChange)="agregarRol(u, $event.value)" class="sel">
              @for (r of roles; track r) { <mat-option [value]="r">{{ r }}</mat-option> }</mat-select></td>
          </tr>
        }
      </tbody>
    </table>
    <p class="sub">{{ total() }} usuarios</p>`,
  styles: `.filtros { display: flex; gap: 12px; align-items: center; } .rolchip { cursor: pointer; margin-right: 4px; } .sel { width: 140px; }`,
})
export class Usuarios {
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  protected roles = ['PACIENTE', 'LABORATORISTA', 'MEDICO', 'ADMIN'];
  protected buscar = ''; protected rol = '';
  protected items = signal<Json[]>([]);
  protected total = signal(0);
  protected cargando = signal(false);
  protected fh = fechaHora;
  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    try {
      const p = await this.api.get<Pagina>('/api/usuarios', { buscar: this.buscar, rol: this.rol, size: 100 });
      this.items.set(p.items); this.total.set(p.total);
    } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  async nuevo() {
    const cat = await this.api.get('/api/usuarios/catalogos');
    const ok = await firstValueFrom(this.dialog.open(DialogoPersonal, { data: { especialidades: cat['especialidades'] } }).afterClosed());
    if (ok) await this.cargar();
  }

  async activo(u: Json, activo: boolean) {
    await this.api.ejecutar(() => this.api.patch(`/api/usuarios/${u['usuario_id']}/estado`, { activo }),
      activo ? 'Cuenta activada' : 'Cuenta desactivada (sesiones revocadas)');
    await this.cargar();
  }
  async agregarRol(u: Json, r: string) {
    await this.api.ejecutar(() => this.api.put(`/api/usuarios/${u['usuario_id']}/roles`, { agregar: [r] }), `Rol ${r} asignado`);
    await this.cargar();
  }
  async quitarRol(u: Json, r: string) {
    await this.api.ejecutar(() => this.api.put(`/api/usuarios/${u['usuario_id']}/roles`, { quitar: [r] }), `Rol ${r} retirado`);
    await this.cargar();
  }
}

// ------------------------------------------------------------------ replicación y operación
@Component({
  imports: [...BASE, FormsModule, MatFormFieldModule, MatInputModule],
  template: `
    <div class="titulo"><h2>Replicación y operación</h2><button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    @if (salud(); as s) {
      <mat-card><mat-card-content><h3>Disponibilidad</h3>
        <p>Azure SQL: <app-estado [valor]="s.azure_sql?.estado" /> ({{ s.azure_sql?.latencia_ms }} ms) ·
           Supabase: <app-estado [valor]="s.supabase?.estado" /> · Modo de la API: <strong>{{ s.breaker?.modo }}</strong> ({{ s.instancia }})</p>
      </mat-card-content></mat-card>
    }
    @if (rep(); as r) {
      <mat-card><mat-card-content><h3>Estado por destino</h3>
        <table class="tabla"><thead><tr><th>Destino</th><th>Sincronizados</th><th>Pendientes</th><th>Con error</th><th>Fallidos</th><th>Última sincronización</th><th>Lag promedio</th></tr></thead>
          <tbody>@for (x of r.resumen; track x.destino) {
            <tr><td>{{ x.destino }}</td><td>{{ x.sincronizados }}</td><td>{{ x.pendientes }}</td><td>{{ x.con_error }}</td><td>{{ x.fallidos }}</td>
              <td>{{ fh(x.ultima_sincronizacion) }}</td><td>{{ x.lag_promedio_ms !== null ? (x.lag_promedio_ms / 1000).toFixed(1) + ' s' : '—' }}</td></tr> }</tbody></table>
      </mat-card-content></mat-card>
      <mat-card><mat-card-content><h3>Últimas ejecuciones del worker</h3>
        <table class="tabla"><thead><tr><th>Destino</th><th>Inicio</th><th>Leídos</th><th>OK</th><th>Fallidos</th><th>Rango outbox</th><th>Estado</th></tr></thead>
          <tbody>@for (e of r.ultimas_ejecuciones; track e.id) {
            <tr><td>{{ e.destino }}</td><td>{{ fh(e.inicio) }}</td><td>{{ e.leidos }}</td><td>{{ e.exitosos }}</td><td>{{ e.fallidos }}</td>
              <td>{{ e.desde_outbox_id }}–{{ e.hasta_outbox_id }}</td><td><app-estado [valor]="e.estado" /></td></tr>
          } @empty { <tr><td colspan="7" class="vacio">Sin ejecuciones.</td></tr> }</tbody></table>
      </mat-card-content></mat-card>
    }
    <mat-card><mat-card-content><h3>Operaciones</h3>
      <div class="acciones">
        <mat-form-field subscriptSizing="dynamic"><mat-label>Desde</mat-label><input matInput type="date" [(ngModel)]="desde"></mat-form-field>
        <mat-form-field subscriptSizing="dynamic"><mat-label>Hasta</mat-label><input matInput type="date" [(ngModel)]="hasta"></mat-form-field>
        <button mat-stroked-button (click)="generar()"><mat-icon>event</mat-icon>Generar franjas</button>
        <button mat-stroked-button (click)="expirar()"><mat-icon>timer_off</mat-icon>Expirar pagos vencidos</button>
      </div>
    </mat-card-content></mat-card>`,
  styles: `mat-card { margin-bottom: 12px; }`,
})
export class Replicacion {
  private api = inject(ApiService);
  protected rep = signal<Json | null>(null);
  protected salud = signal<Json | null>(null);
  protected fh = fechaHora;
  protected desde = hoyIso();
  protected hasta = new Date(Date.now() + 30 * 864e5).toLocaleDateString('en-CA');
  constructor() { this.cargar(); }

  async cargar() {
    try {
      const [r, s] = await Promise.all([this.api.get('/api/admin/replicacion'), this.api.get('/health/ready').catch(() => null)]);
      this.rep.set(r); this.salud.set(s);
    } catch (e) { this.api.fallo(e); }
  }
  async generar() {
    await this.api.ejecutar(async () => {
      const r = await this.api.post('/api/citas/franjas/generar', { desde: this.desde, hasta: this.hasta });
      this.api.ok(`Franjas creadas: ${r['franjas_creadas']}`);
    });
  }
  async expirar() {
    await this.api.ejecutar(async () => { const r = await this.api.post('/api/pagos/expirar'); this.api.ok(`Pagos expirados: ${r['pagos_expirados']}`); });
  }
}

// ------------------------------------------------------------------ notificaciones
@Component({
  imports: [...BASE, FormsModule, MatButtonToggleModule],
  template: `
    <div class="titulo"><h2>Notificaciones (Resend)</h2>
      <mat-button-toggle-group [(ngModel)]="estado" (change)="cargar()">
        <mat-button-toggle value="">Todas</mat-button-toggle><mat-button-toggle value="PENDIENTE">Pendientes</mat-button-toggle>
        <mat-button-toggle value="ENVIADA">Enviadas</mat-button-toggle><mat-button-toggle value="FALLIDA">Fallidas</mat-button-toggle>
      </mat-button-toggle-group>
      <button mat-flat-button (click)="procesar()"><mat-icon>send</mat-icon>Procesar cola ahora</button></div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>#</th><th>Destino</th><th>Plantilla</th><th>Entidad</th><th>Intentos</th><th>Enviada</th><th>Error</th><th>Estado</th></tr></thead>
      <tbody>@for (n of items(); track n.id) {
        <tr><td>{{ n.id }}</td><td>{{ n.email_destino }}</td><td>{{ n.plantilla }}</td><td>{{ n.entidad }} {{ n.entidad_id }}</td>
          <td>{{ n.intentos }}</td><td>{{ fh(n.enviada_en) }}</td><td class="err">{{ n.ultimo_error ?? '' }}</td><td><app-estado [valor]="n.estado" /></td></tr>
      }</tbody>
    </table>`,
  styles: `.err { max-width: 260px; font-size: 12px; }`,
})
export class Notificaciones {
  private api = inject(ApiService);
  protected estado = '';
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected fh = fechaHora;
  constructor() { this.cargar(); }
  async cargar() {
    this.cargando.set(true);
    try { this.items.set(await this.api.items('/api/notificaciones', { estado: this.estado })); } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }
  async procesar() {
    await this.api.ejecutar(async () => {
      const r = await this.api.post('/api/notificaciones/procesar');
      this.api.ok(`Procesadas ${r['procesadas']}: ${r['enviadas']} enviadas, ${r['fallidas']} fallidas`);
    });
    await this.cargar();
  }
}

// ------------------------------------------------------------------ auditoría, logs y accesos
@Component({
  imports: [...BASE, FormsModule, MatTabsModule, MatFormFieldModule, MatInputModule],
  template: `
    <h2>Auditoría y registros</h2>
    <mat-tab-group (selectedIndexChange)="tab = $event; cargar()">
      <mat-tab label="Cambios en datos">
        <div class="filtros">
          <mat-form-field subscriptSizing="dynamic"><mat-label>Tabla (ej. pagos.pagos)</mat-label><input matInput [(ngModel)]="tabla"></mat-form-field>
          <mat-form-field subscriptSizing="dynamic"><mat-label>Registro id</mat-label><input matInput type="number" [(ngModel)]="registro"></mat-form-field>
          <button mat-stroked-button (click)="cargar()">Filtrar</button>
        </div>
        <table class="tabla"><thead><tr><th>#</th><th>Fecha</th><th>Tabla</th><th>Registro</th><th>Acción</th><th>Usuario app</th><th>Instancia</th><th>Antes → después</th></tr></thead>
          <tbody>@for (a of items(); track a.id) {
            <tr><td>{{ a.id }}</td><td>{{ fh(a.created_at) }}</td><td>{{ a.tabla }}</td><td>{{ a.registro_id }}</td><td>{{ a.accion }}</td>
              <td>{{ a.usuario_app ?? '—' }}</td><td>{{ a.instancia_api ?? '—' }}</td><td class="json">{{ resumen(a) }}</td></tr>
          }</tbody></table>
      </mat-tab>
      <mat-tab label="Eventos y errores">
        <table class="tabla"><thead><tr><th>Fecha</th><th>Nivel</th><th>Origen</th><th>Endpoint</th><th>Estado HTTP</th><th>Mensaje</th></tr></thead>
          <tbody>@for (l of items(); track l.id) {
            <tr><td>{{ fh(l.created_at) }}</td><td>{{ l.nivel }}</td><td>{{ l.origen }}</td><td>{{ l.metodo_http }} {{ l.endpoint }}</td><td>{{ l.status_code }}</td><td>{{ l.mensaje }}</td></tr>
          } @empty { <tr><td class="vacio">Sin eventos.</td></tr> }</tbody></table>
      </mat-tab>
      <mat-tab label="Accesos">
        <table class="tabla"><thead><tr><th>Fecha</th><th>Correo</th><th>Resultado</th><th>Motivo</th><th>IP</th></tr></thead>
          <tbody>@for (a of items(); track a.id) {
            <tr><td>{{ fh(a.created_at) }}</td><td>{{ a.email }}</td><td><app-estado [valor]="a.exito ? 'OK' : 'FALLIDO'" /></td><td>{{ a.motivo ?? '' }}</td><td>{{ a.ip }}</td></tr>
          }</tbody></table>
      </mat-tab>
    </mat-tab-group>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }`,
  styles: `.filtros { display: flex; gap: 12px; align-items: center; margin: 12px 0; } .json { font-size: 11px; max-width: 380px; word-break: break-all; }`,
})
export class Auditoria {
  private api = inject(ApiService);
  protected tab = 0;
  protected tabla = ''; protected registro: number | null = null;
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected fh = fechaHora;
  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    this.items.set([]);
    try {
      const ruta = ['/api/admin/auditoria', '/api/admin/logs', '/api/admin/accesos'][this.tab];
      const q = this.tab === 0 ? { tabla: this.tabla, registro_id: this.registro } : {};
      this.items.set(await this.api.items(ruta, q));
    } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  /** Muestra solo los campos que cambiaron entre valores_antes y valores_despues. */
  protected resumen(a: Json): string {
    const antes = a['valores_antes'] ? JSON.parse(a['valores_antes']) : {};
    const despues = a['valores_despues'] ? JSON.parse(a['valores_despues']) : {};
    const campos = Object.keys({ ...antes, ...despues }).filter(k => !['row_ver', 'updated_at'].includes(k) && JSON.stringify(antes[k]) !== JSON.stringify(despues[k]));
    return campos.slice(0, 6).map(k => `${k}: ${antes[k] ?? '∅'} → ${despues[k] ?? '∅'}`).join(' · ') || '—';
  }
}
