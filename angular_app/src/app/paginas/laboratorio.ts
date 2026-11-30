import { Component, QueryList, ViewChildren, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatMenuModule } from '@angular/material/menu';
import { firstValueFrom, forkJoin, map } from 'rxjs';
import { ApiService, Json, Pagina } from '../core/api.service';
import { API_BASE } from '../core/config';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { ConsultaAuto, paginaVacia, parametros, todas } from '../shared/consulta-auto';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { EstadoComponent } from '../shared/componentes';
import { DialogoConfirmar, DialogoSolicitud, DialogoTexto } from '../shared/dialogos';
import { dinero, fechaHora, hora } from '../shared/formato';
import { fechaValida, hoyEcuador } from '../shared/reglas-entrada';

const UI = [RouterLink, MatIconModule, LabAvisos, LabVacio, LabPaginacion];

class BandejaPaginada {
  protected http = inject(HttpClient);
  protected pagina = signal(1);
  protected auto: ConsultaAuto<Pagina, Json>;
  protected items = computed(() => this.auto.datos().items);
  constructor(private ruta: string, private filtro: Json = {}) {
    this.auto = new ConsultaAuto<Pagina, Json>(paginaVacia(), { ...filtro, page: 1, size: 25 },
      q => this.http.get<Pagina>(API_BASE + ruta, { params: parametros(q) }),
      p => {
        const ultima = Math.max(1, Math.ceil(p.total / 25));
        if (this.pagina() > ultima) queueMicrotask(() => this.irPagina(ultima));
      });
  }
  protected irPagina(n: number): void {
    this.pagina.set(n);
    this.auto.cambiar({ ...this.filtro, page: n, size: 25 });
  }
}

@Component({
  imports: [...UI, EstadoComponent],
  templateUrl: './lab-trabajo.html',
  styleUrl: './laboratorio.scss',
})
export class Trabajo extends BandejaPaginada {
  private api = inject(ApiService);
  protected guardandoId = signal<number | null>(null);
  protected urgentes = computed(() => this.items().filter(d => d['prioridad'] === 'URGENTE').length);
  protected sinMuestra = computed(() => this.items().filter(d => d['estado'] === 'PENDIENTE').length);
  constructor() { super('/api/solicitudes/trabajo'); }

  async muestra(d: Json): Promise<void> {
    if (this.guardandoId() !== null) return;
    const liberar = this.auto.pausar();
    this.guardandoId.set(d['detalle_id']);
    try {
      await this.api.ejecutar(async () => {
        const r = await this.api.post('/api/solicitudes/detalle/' + d['detalle_id'] + '/muestra');
        this.api.ok('Muestra registrada: ' + r['codigo_muestra']);
      });
    } finally {
      this.guardandoId.set(null);
      liberar();
    }
  }
}

@Component({
  imports: UI,
  templateUrl: './lab-validar.html',
  styleUrl: './laboratorio.scss',
})
export class PorValidar extends BandejaPaginada {
  protected fh = fechaHora;
  constructor() { super('/api/resultados', { estado: 'BORRADOR' }); }
}

@Component({
  imports: [...UI, EstadoComponent, CampoDirective, FormsModule, MatMenuModule],
  templateUrl: './lab-agenda.html',
  styleUrl: './laboratorio.scss',
})
export class Agenda {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private http = inject(HttpClient);
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  protected dia = hoyEcuador();
  private seguirHoy = true;
  protected pagina = signal(1);
  protected ocupado = signal(false);
  protected auto = new ConsultaAuto<Json[], string>([], this.dia,
    dia => {
      const fecha = this.seguirHoy ? hoyEcuador() : dia;
      this.dia = fecha;
      return todas(this.http, '/api/citas', { fecha }, 'cita_id').pipe(
        map(xs => xs.sort((a, b) => String(a['hora_inicio']).localeCompare(String(b['hora_inicio'])) ||
          Number(a['cita_id']) - Number(b['cita_id']))),
      );
    }, xs => this.pagina.set(Math.min(this.pagina(), Math.max(1, Math.ceil(xs.length / 25)))));
  protected visibles = computed(() => this.auto.datos().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected porAtender = computed(() => this.auto.datos().filter(c => ['RESERVADA', 'CONFIRMADA'].includes(c['estado'])).length);
  protected atendidas = computed(() => this.auto.datos().filter(c => c['estado'] === 'ATENDIDA').length);
  protected h = hora;
  private liberarMenu?: () => void;

  protected cambiarDia(): void {
    this.seguirHoy = this.dia === hoyEcuador();
    this.pagina.set(1);
    this.auto.cambiar(fechaValida(this.dia) && validarCampos(this.campos, false) ? this.dia : null);
  }
  protected abrirMenu(): void { this.liberarMenu?.(); this.liberarMenu = this.auto.pausar(); }
  protected cerrarMenu(): void { this.liberarMenu?.(); this.liberarMenu = undefined; }

  async estado(c: Json, estado: string): Promise<void> {
    if (this.ocupado()) return;
    const liberar = this.auto.pausar();
    this.ocupado.set(true);
    try {
      await this.api.ejecutar(async () => {
        const r = await this.api.getEtag('/api/citas/' + c['cita_id']);
        await this.api.patch('/api/citas/' + c['cita_id'] + '/estado', { estado }, { ifMatch: r.etag });
      }, 'Estado de la cita actualizado');
    } finally { this.ocupado.set(false); liberar(); }
  }
  async solicitud(c: Json): Promise<void> {
    if (this.ocupado()) return;
    const liberar = this.auto.pausar();
    this.ocupado.set(true);
    try {
      const s = await firstValueFrom(this.dialog.open(DialogoSolicitud, {
        data: { pacienteId: c['paciente_id'], pacienteNombre: c['paciente'], citaId: c['cita_id'] },
        maxWidth: '95vw',
      }).afterClosed());
      if (s) await this.router.navigate(['/solicitudes', s['solicitud_id']]);
    } finally { this.ocupado.set(false); liberar(); }
  }
}

@Component({
  imports: [...UI, EstadoComponent],
  templateUrl: './lab-pagos.html',
  styleUrl: './laboratorio.scss',
})
export class PagosVentanilla {
  private http = inject(HttpClient);
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  protected pagina = signal(1);
  protected ocupado = signal(false);
  protected auto = new ConsultaAuto<Json[], boolean>([], true, () =>
    forkJoin(['TRANSFERENCIA', 'QR'].flatMap(metodo =>
      ['PROCESANDO', 'PENDIENTE'].map(estado => todas(this.http, '/api/pagos', { metodo, estado }, 'pago_id')),
    )).pipe(map(grupos =>
      [...new Map(grupos.flat().map(p => [p['pago_id'], p])).values()].sort((a, b) =>
        Number(Boolean(b['referencia_externa'])) - Number(Boolean(a['referencia_externa'])) ||
        Number(a['pago_id']) - Number(b['pago_id'])),
    )), xs => this.pagina.set(Math.min(this.pagina(), Math.max(1, Math.ceil(xs.length / 25)))));
  protected visibles = computed(() => this.auto.datos().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected conComprobante = computed(() => this.auto.datos().filter(p => p['referencia_externa']).length);
  protected monto = computed(() => this.auto.datos().reduce((s, p) => s + Number(p['monto'] || 0), 0));
  protected d = dinero;
  protected fh = fechaHora;

  async resolver(fila: Json, aprobado: boolean): Promise<void> {
    if (this.ocupado()) return;
    const liberar = this.auto.pausar();
    this.ocupado.set(true);
    try {
      // Comprobar el estado vigente antes de pedir la decisión.
      const p = await this.api.get('/api/pagos/' + fila['pago_id']);
      if (!['PENDIENTE', 'PROCESANDO'].includes(p['estado'])) {
        this.api.ok('Este pago ya fue procesado. Se actualizará el listado.');
        return;
      }
      let cuerpo: Json;
      if (aprobado && p['referencia_externa']) {
        const ok = await firstValueFrom(this.dialog.open(DialogoConfirmar, { data: {
          titulo: 'Confirmar pago ' + p['codigo'], accion: 'Confirmar pago',
          mensaje: '¿Verificaste la acreditación de ' + this.d(p['monto']) +
            ' con el comprobante ' + p['referencia_externa'] + '?',
        }}).afterClosed());
        if (!ok) return;
        cuerpo = { aprobado: true };
      } else {
        const texto = await firstValueFrom(this.dialog.open(DialogoTexto, { data: {
          titulo: (aprobado ? 'Confirmar' : 'Rechazar') + ' pago ' + p['codigo'],
          etiqueta: aprobado ? 'Número de comprobante' : 'Motivo del rechazo',
          minimo: aprobado ? 2 : 3, maximo: aprobado ? 120 : 300,
          tipo: aprobado ? 'comprobante' : 'texto', lineas: 1,
        }}).afterClosed());
        if (!texto) return;
        cuerpo = aprobado ? { aprobado, comprobante: texto } : { aprobado, motivo: texto };
      }
      // El usuario debe revisar de nuevo si otro cliente cambió el comprobante.
      const actual = await this.api.get('/api/pagos/' + p['pago_id']);
      if (actual['estado'] !== p['estado'] || actual['referencia_externa'] !== p['referencia_externa'] ||
          Number(actual['monto']) !== Number(p['monto'])) {
        this.api.ok('El pago cambió durante la revisión. Revísalo nuevamente.');
        return;
      }
      await this.api.ejecutar(() => this.api.post('/api/pagos/' + p['pago_id'] + '/confirmar-manual', cuerpo),
        aprobado ? 'Pago aprobado; se notificó al paciente' : 'Pago rechazado');
    } catch (e) { this.api.fallo(e); }
    finally { this.ocupado.set(false); liberar(); }
  }
}

