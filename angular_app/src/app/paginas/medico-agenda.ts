import { Component, QueryList, ViewChildren, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { MatIconModule } from '@angular/material/icon';
import { MatMenuModule } from '@angular/material/menu';
import { MatDialog } from '@angular/material/dialog';
import { firstValueFrom, map } from 'rxjs';
import { ApiService, Json } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { ConsultaAuto, todas } from '../shared/consulta-auto';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { DialogoAsignarMedico } from '../shared/dialogo-asignar-medico';
import { claseEstado, hora } from '../shared/formato';
import { fechaValida, hoyEcuador, validarValor } from '../shared/reglas-entrada';
function normalizar(v: unknown): string { return String(v ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim(); }
function busquedaValida(v: unknown): boolean { return !validarValor(v, { tipo: 'busqueda', max: 60 }); }
function horaEcuador(): string { return new Intl.DateTimeFormat('en-GB', { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hour12: false }).format(new Date()); }

@Component({
  imports: [RouterLink, MatIconModule, LabAvisos, LabVacio, LabPaginacion, CampoDirective, FormsModule, MatMenuModule],
  templateUrl: './medico-agenda.html',
  styleUrl: './laboratorio.scss',
})
export class AgendaMedica {
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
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
    { valor: 'RESERVADA', texto: 'Reservadas' },
    { valor: 'CONFIRMADA', texto: 'En consulta' },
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
      (!texto || [c['paciente'], c['cedula'], c['codigo'], c['motivo'], c['medico']].some(v => normalizar(v).includes(texto))));
  });
  protected visibles = computed(() => this.filtradas().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected porAtender = computed(() => this.auto.datos().filter(c => ['RESERVADA', 'CONFIRMADA'].includes(c['estado'])).length);
  protected atendidas = computed(() => this.auto.datos().filter(c => c['estado'] === 'ATENDIDA').length);
  protected filtrando = computed(() => !!this.busqueda().trim() || !!this.estadoCita());
  protected h = hora;
  protected claseEstado = claseEstado;
  private liberarMenu?: () => void;

  // Consulta médica: RESERVADA → En consulta (CONFIRMADA) → ATENDIDA por su médico.
  protected etiquetaCita(estado: string): string {
    return ({ RESERVADA: 'Reservada', CONFIRMADA: 'En consulta', ATENDIDA: 'Atendida', NO_ASISTIO: 'No asistió', CANCELADA: 'Cancelada' } as Record<string, string>)[estado] ?? estado;
  }
  private fechaCita(c: Json): string { return String(c['fecha'] ?? '').slice(0, 10); }
  /** Iniciar consulta: solo su médico y el día programado. */
  protected puedeIniciar(c: Json): boolean { return this.auth.rol() === 'MEDICO' && c['estado'] === 'RESERVADA' && this.fechaCita(c) === hoyEcuador(); }
  /** No asistió: solo cuando ya pasó la hora de inicio. */
  protected puedeNoAsistio(c: Json): boolean {
    if (this.auth.rol() !== 'MEDICO' || c['estado'] !== 'RESERVADA') return false;
    const f = this.fechaCita(c), hoy = hoyEcuador();
    return f < hoy || (f === hoy && String(c['hora_inicio'] ?? '').slice(0, 5) < horaEcuador());
  }
  protected puedeFinalizar(c: Json): boolean {
    return this.auth.rol() === 'MEDICO' && c['estado'] === 'CONFIRMADA' && this.fechaCita(c) === hoyEcuador();
  }
  protected puedeAsignar(c: Json): boolean {
    return this.auth.rol() === 'ADMIN' && this.fechaCita(c) >= hoyEcuador() &&
      (c['estado'] === 'RESERVADA' || (c['estado'] === 'CONFIRMADA' && !c['medico_id']));
  }
  protected async asignar(c: Json) {
    if (this.ocupado()) return;
    const liberar = this.auto.pausar(); this.ocupado.set(true);
    try {
      const r = await this.api.getEtag('/api/citas/' + c['cita_id']);
      await firstValueFrom(this.dialog.open(DialogoAsignarMedico, { data: r, width: '560px', maxWidth: '95vw' }).afterClosed());
    } catch (e) { this.api.fallo(e); }
    finally { this.ocupado.set(false); liberar(); }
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

  async estado(c: Json, estado: 'CONFIRMADA' | 'ATENDIDA' | 'NO_ASISTIO'): Promise<void> {
    if (this.ocupado()) return;
    if (estado === 'ATENDIDA' && !this.puedeFinalizar(c)) return;
    if (estado === 'CONFIRMADA' && !this.puedeIniciar(c)) return;
    if (estado === 'NO_ASISTIO' && !this.puedeNoAsistio(c)) return;
    const liberar = this.auto.pausar();
    this.ocupado.set(true);
    try {
      await this.api.ejecutar(async () => {
        const r = await this.api.getEtag('/api/citas/' + c['cita_id']);
        await this.api.patch('/api/citas/' + c['cita_id'] + '/estado', { estado }, { ifMatch: r.etag });
      }, estado === 'CONFIRMADA' ? 'Consulta iniciada' : estado === 'ATENDIDA' ? 'Consulta finalizada' : 'Inasistencia registrada');
    } finally { this.ocupado.set(false); liberar(); }
  }
}

