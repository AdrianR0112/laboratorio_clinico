import { Component, DestroyRef, Directive, QueryList, ViewChildren, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatMenuModule } from '@angular/material/menu';
import { Subject, debounceTime, firstValueFrom, forkJoin, map } from 'rxjs';
import { ApiService, Json, Pagina } from '../core/api.service';
import { API_BASE } from '../core/config';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { ConsultaAuto, paginaVacia, parametros, todas } from '../shared/consulta-auto';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { EstadoComponent } from '../shared/componentes';
import { DialogoConfirmar, DialogoTexto } from '../shared/dialogos';
import { claseEstado, dinero, fechaHora, hora } from '../shared/formato';
import { fechaValida, hoyEcuador, validarValor } from '../shared/reglas-entrada';

const UI = [RouterLink, MatIconModule, LabAvisos, LabVacio, LabPaginacion];
const FILTROS = [FormsModule, CampoDirective];

/** Texto comparable sin mayúsculas ni tildes (filtros locales). */
function normalizar(v: unknown): string {
  return String(v ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim();
}

/** Misma regla que el campo appCampo="busqueda": letras, números, espacios y ' . -, hasta 60. */
function busquedaValida(v: unknown): boolean {
  return !validarValor(v, { tipo: 'busqueda', max: 60 });
}

/** Hora actual en Ecuador como HH:MM (las citas se agendan en hora local del laboratorio). */
function horaEcuador(): string {
  return new Intl.DateTimeFormat('en-GB', { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hour12: false })
    .format(new Date());
}

/** Valor de un select solo si pertenece a la lista permitida; si no, se ignora. */
function permitido(valor: string, opciones: readonly string[]): string {
  return opciones.includes(valor) ? valor : '';
}

/**
 * Bandeja paginada en la API con filtros: búsqueda (espera 350 ms mientras se escribe), área y los filtros
 * propios de cada bandeja. Solo se consulta con entradas válidas y nunca se envían valores fuera de lista.
 */
@Directive()
abstract class BandejaPaginada {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected http = inject(HttpClient);
  private destroyRef = inject(DestroyRef);
  private cambios$ = new Subject<void>();
  protected pagina = signal(1);
  protected buscar = '';
  protected categoria = '';
  protected categorias = signal<Json[]>([]);
  protected filtrando = signal(false);
  protected auto: ConsultaAuto<Pagina, Json>;
  protected items = computed(() => this.auto.datos().items);
  private filtro: Json;

  constructor(ruta: string, private fijo: Json = {}) {
    this.filtro = { ...fijo };
    this.auto = new ConsultaAuto<Pagina, Json>(paginaVacia(), { ...this.filtro, page: 1, size: 25 },
      q => this.http.get<Pagina>(API_BASE + ruta, { params: parametros(q) }),
      p => {
        const ultima = Math.max(1, Math.ceil(p.total / 25));
        if (this.pagina() > ultima) queueMicrotask(() => this.irPagina(ultima));
      });
    this.cambios$.pipe(debounceTime(350), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.aplicar());
    this.http.get<Json[]>(API_BASE + '/api/publico/categorias').pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe({ next: c => this.categorias.set(Array.isArray(c) ? c : []), error: () => this.categorias.set([]) });
  }

  /** Filtros propios de cada bandeja (ya validados). */
  protected extra(): Json { return {}; }
  protected reiniciarExtra(): void {}

  /** Texto: se consulta cuando el usuario deja de escribir. */
  protected escribir(): void { this.cambios$.next(); }

  protected aplicar(): void {
    if (!validarCampos(this.campos, false)) return;
    const texto = this.buscar.trim();
    const area = /^[1-9][0-9]{0,8}$/.test(String(this.categoria)) ? String(this.categoria) : '';
    this.filtro = { ...this.fijo, ...this.extra(), ...(texto ? { buscar: texto } : {}), ...(area ? { categoria_id: area } : {}) };
    this.filtrando.set(Object.keys(this.filtro).length > Object.keys(this.fijo).length);
    this.pagina.set(1);
    this.auto.cambiar({ ...this.filtro, page: 1, size: 25 });
  }

  protected limpiar(): void {
    this.buscar = '';
    this.categoria = '';
    this.reiniciarExtra();
    queueMicrotask(() => this.aplicar()); // después de que los campos muestren los valores vacíos
  }

  protected irPagina(n: number): void {
    this.pagina.set(n);
    this.auto.cambiar({ ...this.filtro, page: n, size: 25 });
  }
}

@Component({
  imports: [...UI, ...FILTROS, EstadoComponent],
  templateUrl: './lab-trabajo.html',
  styleUrl: './laboratorio.scss',
})
export class Trabajo extends BandejaPaginada {
  private api = inject(ApiService);
  protected guardandoId = signal<number | null>(null);
  protected etapa = '';
  protected porResultado = computed(() => this.items().filter(d => d['estado'] !== 'PENDIENTE').length);
  protected sinMuestra = computed(() => this.items().filter(d => d['estado'] === 'PENDIENTE').length);
  private ruta = inject(ActivatedRoute);
  constructor() { super('/api/solicitudes/trabajo'); }

  ngOnInit(): void {
    const buscar = this.ruta.snapshot.queryParamMap.get('buscar') ?? '';
    if (buscar && busquedaValida(buscar)) { this.buscar = buscar; this.aplicar(); }
  }

  protected override extra(): Json {
    const etapa = permitido(this.etapa, ['MUESTRA', 'RESULTADO']);
    return etapa ? { etapa } : {};
  }
  protected override reiniciarExtra(): void { this.etapa = ''; }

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
  imports: [...UI, ...FILTROS],
  templateUrl: './lab-validar.html',
  styleUrl: './laboratorio.scss',
})
export class PorValidar extends BandejaPaginada {
  protected fh = fechaHora;
  protected valores = '';
  constructor() { super('/api/resultados', { estado: 'BORRADOR' }); }

  protected override extra(): Json {
    const v = permitido(this.valores, ['fuera', 'normal']);
    return v ? { fuera_rango: v === 'fuera' } : {};
  }
  protected override reiniciarExtra(): void { this.valores = ''; }
}

@Component({
  imports: [...UI, CampoDirective, FormsModule, MatMenuModule],
  templateUrl: './lab-agenda.html',
  styleUrl: './laboratorio.scss',
})
export class Agenda {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private http = inject(HttpClient);
  private api = inject(ApiService);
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
    }, () => this.ajustarPagina());

  // Filtros locales: las citas del día ya están cargadas completas.
  protected readonly estadosCita = [
    { valor: '', texto: 'Todas' },
    { valor: 'POR_ATENDER', texto: 'Por atender' },
    { valor: 'ATENDIDA', texto: 'Atendidas' },
    { valor: 'NO_ASISTIO', texto: 'No asistió' },
    { valor: 'CANCELADA', texto: 'Canceladas' },
  ] as const;
  protected busqueda = signal('');
  protected estadoCita = signal('');
  protected filtradas = computed(() => {
    const texto = normalizar(this.busqueda());
    const estado = this.estadoCita();
    return this.auto.datos().filter(c =>
      (!estado || (estado === 'POR_ATENDER' ? ['RESERVADA', 'CONFIRMADA'].includes(c['estado']) : c['estado'] === estado)) &&
      (!texto || [c['paciente'], c['cedula'], c['codigo'], c['motivo'], c['solicitud_codigo']].some(v => normalizar(v).includes(texto))));
  });
  protected visibles = computed(() => this.filtradas().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected porAtender = computed(() => this.auto.datos().filter(c => ['RESERVADA', 'CONFIRMADA'].includes(c['estado'])).length);
  protected atendidas = computed(() => this.auto.datos().filter(c => c['estado'] === 'ATENDIDA').length);
  protected filtrando = computed(() => !!this.busqueda().trim() || !!this.estadoCita());
  protected h = hora;
  protected claseEstado = claseEstado;
  private liberarMenu?: () => void;

  // ---- flujo de recepción: RESERVADA → Llegó (CONFIRMADA) → ATENDIDA automática al tomar la muestra
  protected etiquetaCita(estado: string): string {
    return ({ RESERVADA: 'Reservada', CONFIRMADA: 'Llegó', ATENDIDA: 'Atendida', NO_ASISTIO: 'No asistió', CANCELADA: 'Cancelada' } as Record<string, string>)[estado] ?? estado;
  }
  private fechaCita(c: Json): string { return String(c['fecha'] ?? '').slice(0, 10); }
  /** Registrar llegada: solo el día de la cita y si aún está reservada. */
  protected puedeLlegar(c: Json): boolean { return c['estado'] === 'RESERVADA' && this.fechaCita(c) === hoyEcuador(); }
  /** No asistió: solo cuando ya pasó la hora de inicio. */
  protected puedeNoAsistio(c: Json): boolean {
    if (c['estado'] !== 'RESERVADA') return false;
    const f = this.fechaCita(c), hoy = hoyEcuador();
    return f < hoy || (f === hoy && String(c['hora_inicio'] ?? '').slice(0, 5) < horaEcuador());
  }
  protected cuantas(valor: string): number {
    const xs = this.auto.datos();
    if (!valor) return xs.length;
    return valor === 'POR_ATENDER' ? this.porAtender() : xs.filter(c => c['estado'] === valor).length;
  }
  protected buscarCita(v: string): void {
    if (!busquedaValida(v)) return;
    this.busqueda.set(v);
    this.pagina.set(1);
  }
  protected elegirEstado(valor: string): void {
    if (!this.estadosCita.some(e => e.valor === valor)) return;
    this.estadoCita.set(valor);
    this.pagina.set(1);
  }
  protected limpiarFiltros(): void { this.busqueda.set(''); this.estadoCita.set(''); this.pagina.set(1); }
  private ajustarPagina(): void {
    this.pagina.set(Math.min(this.pagina(), Math.max(1, Math.ceil(this.filtradas().length / 25))));
  }

  protected cambiarDia(): void {
    this.seguirHoy = this.dia === hoyEcuador();
    this.pagina.set(1);
    this.auto.cambiar(fechaValida(this.dia) && validarCampos(this.campos, false) ? this.dia : null);
  }
  protected abrirMenu(): void { this.liberarMenu?.(); this.liberarMenu = this.auto.pausar(); }
  protected cerrarMenu(): void { this.liberarMenu?.(); this.liberarMenu = undefined; }

  async estado(c: Json, estado: 'CONFIRMADA' | 'NO_ASISTIO'): Promise<void> {
    if (this.ocupado()) return;
    if (estado === 'CONFIRMADA' && !this.puedeLlegar(c)) return;
    if (estado === 'NO_ASISTIO' && !this.puedeNoAsistio(c)) return;
    const liberar = this.auto.pausar();
    this.ocupado.set(true);
    try {
      await this.api.ejecutar(async () => {
        const r = await this.api.getEtag('/api/citas/' + c['cita_id']);
        await this.api.patch('/api/citas/' + c['cita_id'] + '/estado', { estado }, { ifMatch: r.etag });
      }, estado === 'CONFIRMADA' ? 'Llegada registrada' : 'Cita marcada como no asistió');
    } finally { this.ocupado.set(false); liberar(); }
  }
}

@Component({
  imports: [...UI, ...FILTROS, EstadoComponent],
  templateUrl: './lab-pagos.html',
  styleUrl: './laboratorio.scss',
})
export class PagosVentanilla {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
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
    )), () => this.pagina.set(Math.min(this.pagina(), Math.max(1, Math.ceil(this.filtrados().length / 25)))));

  // Filtros locales: los pagos pendientes ya están cargados completos.
  protected busqueda = signal('');
  protected metodo = signal('');
  protected comprobante = signal('');
  protected filtrados = computed(() => {
    const texto = normalizar(this.busqueda());
    const metodo = this.metodo(), comprobante = this.comprobante();
    return this.auto.datos().filter(p =>
      (!metodo || p['metodo'] === metodo) &&
      (!comprobante || (comprobante === 'con') === Boolean(p['referencia_externa'])) &&
      (!texto || [p['paciente'], p['cedula'], p['codigo'], p['solicitud_codigo'], p['referencia_externa']]
        .some(v => normalizar(v).includes(texto))));
  });
  protected filtrando = computed(() => !!this.busqueda().trim() || !!this.metodo() || !!this.comprobante());
  protected visibles = computed(() => this.filtrados().slice((this.pagina() - 1) * 25, this.pagina() * 25));

  protected buscarPago(v: string): void {
    if (!busquedaValida(v)) return;
    this.busqueda.set(v);
    this.pagina.set(1);
  }
  protected elegirMetodo(v: string): void { this.metodo.set(permitido(v, ['TRANSFERENCIA', 'QR'])); this.pagina.set(1); }
  protected elegirComprobante(v: string): void { this.comprobante.set(permitido(v, ['con', 'sin'])); this.pagina.set(1); }
  protected limpiarFiltros(): void {
    this.busqueda.set(''); this.metodo.set(''); this.comprobante.set(''); this.pagina.set(1);
  }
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

