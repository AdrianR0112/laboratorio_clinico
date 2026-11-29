import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatMenuModule } from '@angular/material/menu';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json } from '../core/api.service';
import { EstadoComponent } from '../shared/componentes';
import { DialogoConfirmar, DialogoSolicitud, DialogoTexto } from '../shared/dialogos';
import { dinero, fechaHora, hora, hoyIso } from '../shared/formato';

const COMUNES = [MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, RouterLink];

// ------------------------------------------------------------------ lista de trabajo
@Component({
  imports: [...COMUNES, EstadoComponent],
  template: `
    <div class="titulo"><h2>Lista de trabajo</h2><button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <p class="sub">{{ items().length }} exámenes pagados pendientes (urgentes primero)</p>
    <table class="tabla">
      <thead><tr><th></th><th>Examen</th><th>Paciente</th><th>Solicitud</th><th>Muestra</th><th>Estado</th><th></th></tr></thead>
      <tbody>
        @for (d of items(); track d.detalle_id) {
          <tr>
            <td>@if (d.prioridad === 'URGENTE') { <mat-icon class="urgente" title="Urgente">priority_high</mat-icon> }</td>
            <td>{{ d.examen }}</td>
            <td>{{ d.paciente }}<br><small>CI {{ d.cedula }}</small></td>
            <td><a [routerLink]="['/solicitudes', d.solicitud_id]">{{ d.solicitud }}</a></td>
            <td>{{ d.codigo_muestra ?? '—' }}</td>
            <td><app-estado [valor]="d.estado_resultado ?? d.estado" /></td>
            <td class="acciones">
              @if (d.estado === 'PENDIENTE') {
                <button mat-flat-button [disabled]="ocupado().has(d.detalle_id)" (click)="muestra(d)"><mat-icon>colorize</mat-icon>Tomar muestra</button>
              } @else if (!d.resultado_id) {
                <a mat-flat-button [routerLink]="['/laboratorio/resultado', d.detalle_id]" [queryParams]="{ tipo: d.tipo_examen_id }"><mat-icon>edit_note</mat-icon>Ingresar resultado</a>
              } @else {
                <a mat-stroked-button [routerLink]="['/resultados', d.resultado_id]"><mat-icon>fact_check</mat-icon>Revisar y validar</a>
              }
            </td>
          </tr>
        } @empty { <tr><td colspan="7" class="vacio">No hay exámenes pendientes.</td></tr> }
      </tbody>
    </table>`,
})
export class Trabajo {
  private api = inject(ApiService);
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected ocupado = signal(new Set<number>());

  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    try { this.items.set(await this.api.items('/api/solicitudes/trabajo')); } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  async muestra(d: Json) {
    this.ocupado.update(s => new Set(s).add(d['detalle_id']));
    await this.api.ejecutar(async () => {
      const r = await this.api.post(`/api/solicitudes/detalle/${d['detalle_id']}/muestra`);
      this.api.ok(`Muestra registrada: ${r['codigo_muestra']}`);
    });
    this.ocupado.update(s => { const n = new Set(s); n.delete(d['detalle_id']); return n; });
    await this.cargar();
  }
}

// ------------------------------------------------------------------ por validar
@Component({
  imports: [...COMUNES],
  template: `
    <div class="titulo"><h2>Resultados por validar</h2><button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Examen</th><th>Paciente</th><th>Solicitud</th><th>Registrado por</th><th>Fecha</th><th></th></tr></thead>
      <tbody>
        @for (r of items(); track r.resultado_id) {
          <tr>
            <td>{{ r.examen }}</td><td>{{ r.paciente }}</td><td>{{ r.solicitud_codigo }}</td>
            <td>{{ r.laboratorista }}</td><td>{{ fh(r.fecha_resultado) }}</td>
            <td><a mat-flat-button [routerLink]="['/resultados', r.resultado_id]">Revisar</a></td>
          </tr>
        } @empty { <tr><td colspan="6" class="vacio">No hay resultados pendientes de validación.</td></tr> }
      </tbody>
    </table>`,
})
export class PorValidar {
  private api = inject(ApiService);
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected fh = fechaHora;
  constructor() { this.cargar(); }
  async cargar() {
    this.cargando.set(true);
    try { this.items.set(await this.api.items('/api/resultados', { estado: 'BORRADOR' })); } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }
}

// ------------------------------------------------------------------ agenda del día
@Component({
  imports: [...COMUNES, EstadoComponent, MatMenuModule, MatFormFieldModule, MatInputModule, FormsModule],
  template: `
    <div class="titulo"><h2>Agenda</h2>
      <mat-form-field subscriptSizing="dynamic"><mat-label>Fecha</mat-label>
        <input matInput type="date" [(ngModel)]="dia" (change)="cargar()"></mat-form-field>
      <button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Hora</th><th>Paciente</th><th>Cita</th><th>Motivo</th><th>Estado</th><th></th></tr></thead>
      <tbody>
        @for (c of items(); track c.cita_id) {
          <tr>
            <td><strong>{{ h(c.hora_inicio) }}</strong></td>
            <td><a [routerLink]="['/pacientes', c.paciente_id]">{{ c.paciente }}</a><br><small>CI {{ c.cedula }}</small></td>
            <td>{{ c.codigo }}</td><td>{{ c.motivo ?? '—' }}</td>
            <td><app-estado [valor]="c.estado" /></td>
            <td>
              <button mat-icon-button [matMenuTriggerFor]="m"><mat-icon>more_vert</mat-icon></button>
              <mat-menu #m="matMenu">
                @if (c.estado === 'RESERVADA') { <button mat-menu-item (click)="estado(c, 'CONFIRMADA')">Confirmar</button> }
                @if (c.estado === 'RESERVADA' || c.estado === 'CONFIRMADA') {
                  <button mat-menu-item (click)="estado(c, 'ATENDIDA')">Marcar atendida</button>
                  <button mat-menu-item (click)="estado(c, 'NO_ASISTIO')">No asistió</button>
                  <button mat-menu-item (click)="solicitud(c)">Crear solicitud de exámenes</button>
                }
                <a mat-menu-item [routerLink]="['/pacientes', c.paciente_id]">Ver ficha</a>
              </mat-menu>
            </td>
          </tr>
        } @empty { <tr><td colspan="6" class="vacio">No hay citas para esta fecha.</td></tr> }
      </tbody>
    </table>`,
})
export class Agenda {
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  protected dia = hoyIso();
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected h = hora;
  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    try {
      const xs = await this.api.items('/api/citas', { fecha: this.dia });
      this.items.set(xs.sort((a, b) => String(a['hora_inicio']).localeCompare(String(b['hora_inicio']))));
    } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  /** Control optimista: se lee el ETag vigente y se envía en If-Match. */
  async estado(c: Json, estado: string) {
    await this.api.ejecutar(async () => {
      const r = await this.api.getEtag(`/api/citas/${c['cita_id']}`);
      await this.api.patch(`/api/citas/${c['cita_id']}/estado`, { estado }, { ifMatch: r.etag });
    }, `Cita ${c['codigo']}: ${estado}`);
    await this.cargar();
  }

  async solicitud(c: Json) {
    const s = await firstValueFrom(this.dialog.open(DialogoSolicitud, {
      data: { pacienteId: c['paciente_id'], pacienteNombre: c['paciente'], citaId: c['cita_id'] }, maxWidth: '95vw',
    }).afterClosed());
    if (s) await this.router.navigate(['/solicitudes', s['solicitud_id']]);
  }
}

// ------------------------------------------------------------------ verificación de transferencias y QR
@Component({
  imports: [...COMUNES, EstadoComponent],
  template: `
    <div class="titulo"><h2>Verificación de pagos</h2><button mat-icon-button (click)="cargar()"><mat-icon>refresh</mat-icon></button></div>
    <p class="sub">Transferencias bancarias y pagos con QR. Primero los que ya tienen comprobante reportado por el paciente;
      verifique la acreditación en la cuenta del laboratorio antes de confirmar. Los pagos con PayPal se confirman solos.</p>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Pago</th><th>Paciente</th><th>Solicitud</th><th>Método</th><th>Monto</th><th>Comprobante</th><th>Estado</th><th></th></tr></thead>
      <tbody>
        @for (p of items(); track p.pago_id) {
          <tr>
            <td>{{ p.codigo }}<br><small>{{ fh(p.created_at) }}</small></td><td>{{ p.paciente }}<br><small>CI {{ p.cedula }}</small></td>
            <td><a [routerLink]="['/solicitudes', p.solicitud_id]">{{ p.solicitud_codigo }}</a></td>
            <td>{{ p.metodo_nombre }}</td><td>{{ d(p.monto) }}</td>
            <td>{{ p.referencia_externa ?? 'Sin reportar' }}</td>
            <td><app-estado [valor]="p.estado" /></td>
            <td class="acciones">
              <button mat-stroked-button (click)="resolver(p, false)">Rechazar</button>
              <button mat-flat-button (click)="resolver(p, true)">Confirmar</button>
            </td>
          </tr>
        } @empty { <tr><td colspan="8" class="vacio">No hay pagos pendientes de verificación.</td></tr> }
      </tbody>
    </table>`,
})
export class PagosVentanilla {
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected d = dinero;
  protected fh = fechaHora;
  constructor() { this.cargar(); }

  async cargar() {
    this.cargando.set(true);
    try {
      const consultas = ['TRANSFERENCIA', 'QR'].flatMap(metodo => ['PROCESANDO', 'PENDIENTE'].map(estado =>
        this.api.items('/api/pagos', { estado, metodo })));
      const xs = (await Promise.all(consultas)).flat();
      // Con comprobante reportado (PROCESANDO) primero; luego los más antiguos
      xs.sort((a, b) => (a['estado'] === b['estado'] ? a['pago_id'] - b['pago_id'] : a['estado'] === 'PROCESANDO' ? -1 : 1));
      this.items.set(xs);
    } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }

  async resolver(p: Json, aprobado: boolean) {
    if (aprobado && p['referencia_externa']) {
      // El paciente ya reportó su comprobante: solo se confirma la acreditación
      const ok = await firstValueFrom(this.dialog.open(DialogoConfirmar, { data: {
        titulo: `Confirmar pago ${p['codigo']}`, accion: 'Confirmar pago',
        mensaje: `¿Verificó la acreditación de ${this.d(p['monto'])} con el comprobante ${p['referencia_externa']}?` } }).afterClosed());
      if (!ok) return;
      await this.api.ejecutar(() => this.api.post(`/api/pagos/${p['pago_id']}/confirmar-manual`, { aprobado: true }),
        'Pago aprobado; se notificó al paciente');
      await this.cargar();
      return;
    }
    const texto = await firstValueFrom(this.dialog.open(DialogoTexto, {
      data: { titulo: `${aprobado ? 'Confirmar' : 'Rechazar'} pago ${p['codigo']}`,
              etiqueta: aprobado ? 'Número de comprobante' : 'Motivo del rechazo', minimo: 2, lineas: 1 },
    }).afterClosed());
    if (!texto) return;
    await this.api.ejecutar(() => this.api.post(`/api/pagos/${p['pago_id']}/confirmar-manual`,
      aprobado ? { aprobado, comprobante: texto } : { aprobado, motivo: texto }),
      aprobado ? 'Pago aprobado; se notificó al paciente' : 'Pago rechazado');
    await this.cargar();
  }
}
