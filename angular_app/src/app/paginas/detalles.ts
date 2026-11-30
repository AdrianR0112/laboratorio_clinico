import { Component, inject, input, signal } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { DatoComponent, EstadoComponent, TablaValoresComponent } from '../shared/componentes';
import { DialogoConfirmar, DialogoSeguimiento, DialogoTexto, DialogoTratamiento } from '../shared/dialogos';
import { dinero, fecha, fechaHora } from '../shared/formato';

const BASE = [RouterLink, MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, EstadoComponent, DatoComponent];

// ------------------------------------------------------------------ resultado
@Component({
  imports: [...BASE, TablaValoresComponent],
  template: `
    @if (!r()) { <mat-progress-bar mode="indeterminate" /> }
    @if (r(); as r) {
      <div class="titulo"><h2>{{ r.examen }}</h2><app-estado [valor]="r.estado" /></div>
      <mat-card><mat-card-content>
        <app-dato etiqueta="Paciente" [valor]="r.paciente + ' (' + r.cedula + ')'" />
        <app-dato etiqueta="Solicitud" [valor]="r.solicitud_codigo" />
        <app-dato etiqueta="Muestra" [valor]="(r.codigo_muestra ?? '—') + ' · ' + fh(r.fecha_toma_muestra)" />
        <app-dato etiqueta="Médico solicitante" [valor]="r.medico_solicitante ?? '—'" />
        <app-dato etiqueta="Analizado por" [valor]="r.laboratorista" />
        <app-dato etiqueta="Validado por" [valor]="r.validado_por ? r.validado_por + ' · ' + fh(r.fecha_validacion) : '—'" />
        <app-dato etiqueta="Versión" [valor]="'v' + r.version" />
      </mat-card-content></mat-card>
      <mat-card><mat-card-content><h3>Valores</h3><app-tabla-valores [valores]="r.valores" /></mat-card-content></mat-card>
      @if (r.conclusion) { <mat-card><mat-card-content><h3>Conclusión</h3>{{ r.conclusion }}</mat-card-content></mat-card> }
      <mat-card><mat-card-content>
        <div class="titulo"><h3>Observaciones del médico tratante</h3>
          @if (auth.rol() === 'MEDICO' && publicado()) { <button mat-button (click)="observar()"><mat-icon>add_comment</mat-icon>Agregar</button> }</div>
        @for (o of r.observaciones; track o.id) { <p><strong>{{ o.medico }}</strong> · {{ fh(o.fecha) }}<br>{{ o.observacion }}</p> }
        @empty { <p class="sub">Sin observaciones.</p> }
      </mat-card-content></mat-card>
      <div class="acciones">
        <button mat-flat-button (click)="pdf()"><mat-icon>picture_as_pdf</mat-icon>Descargar PDF</button>
        @if (auth.rol() === 'LABORATORISTA' && r.estado === 'BORRADOR') {
          <button mat-flat-button (click)="validar()"><mat-icon>verified</mat-icon>Validar y publicar</button>
          <a mat-stroked-button [routerLink]="['/laboratorio/resultado', r.detalle_id]" [queryParams]="{ tipo: r.tipo_examen_id, resultado: r.resultado_id }">Editar valores</a>
        }
        @if (auth.rol() === 'LABORATORISTA' && publicado()) {
          <a mat-stroked-button [routerLink]="['/laboratorio/resultado', r.detalle_id]" [queryParams]="{ tipo: r.tipo_examen_id, resultado: r.resultado_id, correccion: 1 }">Corregir resultado</a>
        }
        @if (auth.rol() === 'MEDICO' && publicado()) {
          <button mat-stroked-button (click)="tratamiento()"><mat-icon>medication</mat-icon>Indicar tratamiento</button>
        }
      </div>
    }`,
  styles: `mat-card { margin-bottom: 12px; }`,
})
export class ResultadoDetalle {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  protected r = signal<Json | null>(null);
  private etag: string | null = null;
  protected fh = fechaHora;

  ngOnInit() { this.cargar(); }
  protected publicado = () => ['PUBLICADO', 'CORREGIDO'].includes(this.r()?.['estado']);

  async cargar() {
    try { const x = await this.api.getEtag(`/api/resultados/${this.id()}`); this.etag = x.etag; this.r.set(x.datos); }
    catch (e) { this.api.fallo(e); }
  }

  async pdf() {
    await this.api.ejecutar(() => this.api.descargar(`/api/resultados/${this.id()}/pdf`, `resultado_${this.r()!['solicitud_codigo']}_${this.id()}.pdf`));
  }

  /** Publicación con control optimista: si otro usuario modificó el resultado, la API responde 409. */
  async validar() {
    const ok = await firstValueFrom(this.dialog.open(DialogoConfirmar, {
      data: { titulo: 'Validar y publicar', mensaje: 'El paciente podrá ver el resultado y recibirá una notificación.', accion: 'Publicar' },
    }).afterClosed());
    if (!ok) return;
    await this.api.ejecutar(() => this.api.post(`/api/resultados/${this.id()}/validar`, {}, { ifMatch: this.etag }), 'Resultado publicado');
    await this.cargar();
  }

  async observar() {
    const t = await firstValueFrom(this.dialog.open(DialogoTexto, { data: { titulo: 'Observación médica', etiqueta: 'Observación', minimo: 3, maximo: 2000, tipo: 'texto', lineas: 4 } }).afterClosed());
    if (!t) return;
    await this.api.ejecutar(() => this.api.post(`/api/resultados/${this.id()}/observaciones`, { observacion: t }), 'Observación registrada');
    await this.cargar();
  }

  async tratamiento() {
    const r = this.r()!;
    const t = await firstValueFrom(this.dialog.open(DialogoTratamiento, {
      data: { pacienteId: r['paciente_id'], pacienteNombre: r['paciente'], solicitudId: r['solicitud_id'] }, maxWidth: '95vw' }).afterClosed());
    if (t) await this.router.navigate(['/tratamientos', t['tratamiento_id']]);
  }
}

// ------------------------------------------------------------------ tratamiento
@Component({
  imports: [MatCardModule, MatButtonModule, MatIconModule, MatProgressBarModule, EstadoComponent, DatoComponent],
  template: `
    @if (!t()) { <mat-progress-bar mode="indeterminate" /> }
    @if (t(); as t) {
      <div class="titulo"><h2>{{ t.diagnostico }}</h2><app-estado [valor]="t.estado" /></div>
      <mat-card><mat-card-content>
        <app-dato etiqueta="Paciente" [valor]="t.paciente + ' (' + t.cedula + ')'" />
        <app-dato etiqueta="Médico" [valor]="t.medico + ' · ' + t.especialidad" />
        <app-dato etiqueta="CIE-10" [valor]="t.cie10 ?? '—'" />
        <app-dato etiqueta="Periodo" [valor]="f(t.fecha_inicio) + ' – ' + (t.fecha_fin ? f(t.fecha_fin) : 'en curso')" />
        <app-dato etiqueta="Plan" [valor]="t.descripcion ?? '—'" />
      </mat-card-content></mat-card>
      <mat-card><mat-card-content><h3>Indicaciones</h3>
        <table class="tabla"><thead><tr><th>Medicamento</th><th>Dosis</th><th>Frecuencia</th><th>Días</th><th>Vía</th><th>Notas</th></tr></thead><tbody>
          @for (i of t.indicaciones; track i.id) {
            <tr><td>{{ i.medicamento }}</td><td>{{ i.dosis }}</td><td>{{ i.frecuencia }}</td><td>{{ i.duracion_dias ?? '—' }}</td><td>{{ i.via }}</td><td>{{ i.indicaciones ?? '' }}</td></tr>
          } @empty { <tr><td colspan="6" class="vacio">Sin medicación.</td></tr> }
        </tbody></table>
      </mat-card-content></mat-card>
      <mat-card><mat-card-content>
        <div class="titulo"><h3>Seguimiento</h3>
          @if (auth.rol() === 'MEDICO' && t.estado === 'ACTIVO') { <button mat-button (click)="seguimiento()"><mat-icon>add</mat-icon>Registrar control</button> }</div>
        @for (s of t.seguimientos; track s.id) { <p><app-estado [valor]="s.evolucion" /> {{ s.nota }}<br><small>{{ s.medico }} · {{ fh(s.fecha) }}</small></p> }
        @empty { <p class="sub">Sin controles registrados.</p> }
      </mat-card-content></mat-card>
    }`,
  styles: `mat-card { margin-bottom: 12px; }`,
})
export class TratamientoDetalle {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  protected t = signal<Json | null>(null);
  protected f = fecha; protected fh = fechaHora;

  ngOnInit() { this.cargar(); }
  async cargar() { try { this.t.set(await this.api.get(`/api/tratamientos/${this.id()}`)); } catch (e) { this.api.fallo(e); } }

  async seguimiento() {
    const d = await firstValueFrom(this.dialog.open(DialogoSeguimiento).afterClosed());
    if (!d) return;
    await this.api.ejecutar(() => this.api.post(`/api/tratamientos/${this.id()}/seguimientos`, d), 'Seguimiento registrado');
    await this.cargar();
  }
}

// ------------------------------------------------------------------ solicitud
@Component({
  imports: [...BASE],
  template: `
    @if (!s()) { <mat-progress-bar mode="indeterminate" /> }
    @if (s(); as s) {
      <div class="titulo"><h2>Solicitud {{ s.codigo }}</h2><app-estado [valor]="s.estado" /></div>
      <mat-card><mat-card-content>
        <app-dato etiqueta="Paciente" [valor]="s.paciente + ' (' + s.cedula + ')'" />
        <app-dato etiqueta="Médico solicitante" [valor]="s.medico_solicitante?.trim() || '—'" />
        <app-dato etiqueta="Prioridad" [valor]="s.prioridad" />
        <app-dato etiqueta="Creada" [valor]="fh(s.created_at)" />
        <app-dato etiqueta="Total" [valor]="d(s.total)" />
      </mat-card-content></mat-card>
      <mat-card><mat-card-content><h3>Exámenes</h3>
        <table class="tabla"><tbody>
          @for (e of s.examenes; track e.detalle_id) {
            <tr><td>{{ e.nombre }}</td><td>{{ d(e.precio_unitario) }}</td><td>{{ e.codigo_muestra ?? '' }}</td>
              <td><app-estado [valor]="e.estado_resultado ?? e.estado" /></td>
              <td>@if (e.resultado_id) { <a mat-button [routerLink]="['/resultados', e.resultado_id]">Ver resultado</a> }</td></tr>
          }
        </tbody></table>
      </mat-card-content></mat-card>
      @if (s.estado === 'PENDIENTE_PAGO' && auth.rol() === 'LABORATORISTA') {
        <mat-card><mat-card-content><h3>Cobro en ventanilla</h3>
          <div class="acciones">
            @for (m of ['EFECTIVO', 'TRANSFERENCIA', 'QR']; track m) { <button mat-stroked-button (click)="cobrar(m)">{{ m }}</button> }
          </div>
        </mat-card-content></mat-card>
      }
      <mat-card><mat-card-content><h3>Pagos</h3>
        <table class="tabla"><tbody>
          @for (p of s.pagos; track p.pago_id) {
            <tr><td>{{ p.codigo }}</td><td>{{ p.metodo }}<br><small>{{ p.referencia_externa ?? '' }}</small></td><td>{{ d(p.monto) }}</td><td>{{ fh(p.created_at) }}</td>
              <td>{{ p.motivo_rechazo ?? '' }}</td><td><app-estado [valor]="p.estado" /></td></tr>
          } @empty { <tr><td class="vacio">Sin pagos.</td></tr> }
        </tbody></table>
      </mat-card-content></mat-card>
    }`,
  styles: `mat-card { margin-bottom: 12px; }`,
})
export class SolicitudDetalle {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  protected s = signal<Json | null>(null);
  protected fh = fechaHora; protected d = dinero;

  ngOnInit() { this.cargar(); }
  async cargar() { try { this.s.set(await this.api.get(`/api/solicitudes/${this.id()}`)); } catch (e) { this.api.fallo(e); } }

  /** Registra el pago (Idempotency-Key) y confirma el comprobante en un solo paso. */
  async cobrar(metodo: string) {
    const comp = await firstValueFrom(this.dialog.open(DialogoTexto, {
      data: { titulo: `Cobro en ventanilla (${metodo})`, etiqueta: 'Número de comprobante / recibo', minimo: 2, maximo: 120, tipo: 'comprobante', lineas: 1 } }).afterClosed());
    if (!comp) return;
    await this.api.ejecutar(async () => {
      const r = await this.api.post('/api/pagos', { solicitud_id: Number(this.id()), metodo }, { idempotencia: this.api.clave() });
      await this.api.post(`/api/pagos/${r['pago']['pago_id']}/confirmar-manual`, { aprobado: true, comprobante: comp });
    }, 'Pago registrado y confirmado');
    await this.cargar();
  }
}
