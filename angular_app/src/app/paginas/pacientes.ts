import { HttpClient } from '@angular/common/http';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { API_BASE } from '../core/config';
import { ConsultaAuto, paginaVacia, parametros } from '../shared/consulta-auto';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { Component, DestroyRef, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { firstValueFrom, Subject, debounceTime } from 'rxjs';
import { ApiService, Json, Pagina } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { EstadoComponent } from '../shared/componentes';
import { DialogoSolicitud, DialogoTratamiento } from '../shared/dialogos';
import { DialogoVinculoCita } from '../shared/dialogo-vinculo-cita';
import { dinero, fecha, fechaHora } from '../shared/formato';

@Component({
  imports: [CampoDirective, FormsModule, RouterLink, MatIconModule, LabAvisos, LabVacio, LabPaginacion],
  templateUrl: './lab-pacientes.html',
  styleUrls: ['./laboratorio.scss', './medico-compartido.scss'],
})
export class Pacientes {
  protected auth = inject(AuthService);
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private http = inject(HttpClient);
  private destroyRef = inject(DestroyRef);
  private cambios$ = new Subject<void>();
  // Filtros: la búsqueda espera 350 ms mientras se escribe; las listas se aplican al elegir.
  protected buscar = '';
  protected sexoFiltro = '';
  protected sangre = '';
  protected edad = '';
  protected orden = 'APELLIDO';
  protected readonly sangres = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'] as const;
  protected filtrando = signal(false);
  private aplicado: Json = {};
  protected pagina = signal(1);
  protected f = fecha;
  protected auto = new ConsultaAuto<Pagina, Json>(paginaVacia(), { page: 1, size: 25 },
    q => this.http.get<Pagina>(API_BASE + '/api/pacientes', { params: parametros(q) }),
    p => {
      const ultima = Math.max(1, Math.ceil(p.total / 25));
      if (this.pagina() > ultima) queueMicrotask(() => this.irPagina(ultima));
    });

  constructor() {
    this.cambios$.pipe(debounceTime(350), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.aplicar());
  }
  protected programar(): void { this.cambios$.next(); }

  /** Solo se envían valores de las listas permitidas; la API vuelve a validarlos. */
  protected aplicar(): void {
    if (!validarCampos(this.campos, false)) return;
    const elegir = (v: string, ops: readonly string[]) => (ops.includes(v) ? v : '');
    const filtro: Json = {
      buscar: this.buscar.trim(),
      sexo: elegir(this.sexoFiltro, ['M', 'F', 'O']),
      tipo_sangre: elegir(this.sangre, this.sangres),
      edad: elegir(this.edad, ['MENOR', 'ADULTO', 'MAYOR']),
    };
    this.aplicado = Object.fromEntries(Object.entries(filtro).filter(([, v]) => v));
    this.filtrando.set(Object.keys(this.aplicado).length > 0);
    if (this.orden === 'RECIENTES') this.aplicado['orden'] = 'RECIENTES';
    this.pagina.set(1);
    this.auto.cambiar({ ...this.aplicado, page: 1, size: 25 });
  }
  protected limpiar(): void {
    this.buscar = ''; this.sexoFiltro = ''; this.sangre = ''; this.edad = ''; this.orden = 'APELLIDO';
    queueMicrotask(() => this.aplicar()); // después de que los campos muestren los valores vacíos
  }
  protected irPagina(n: number): void {
    this.pagina.set(n);
    this.auto.cambiar({ ...this.aplicado, page: n, size: 25 });
  }
  protected edadDe(nacimiento: unknown): string {
    if (!nacimiento) return '';
    const d = new Date(String(nacimiento).slice(0, 10) + 'T00:00:00');
    if (!Number.isFinite(d.getTime())) return '';
    const hoy = new Date();
    let anos = hoy.getFullYear() - d.getFullYear();
    if (hoy.getMonth() < d.getMonth() || (hoy.getMonth() === d.getMonth() && hoy.getDate() < d.getDate())) anos--;
    return anos >= 0 ? anos + (anos === 1 ? ' año' : ' años') : '';
  }
  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }
  protected sexo(v: string): string { return ({ M: 'Masculino', F: 'Femenino', O: 'Otro' } as Record<string, string>)[v] ?? '—'; }
}


@Component({
  imports: [RouterLink, MatIconModule, MatProgressBarModule, EstadoComponent],
  template: `
    @if (!p()) { <mat-progress-bar mode="indeterminate" aria-label="Cargando ficha del paciente" /> }
    @if (p(); as p) {
    <section class="gestion ficha">
      <button type="button" class="volver" (click)="volver()"><mat-icon aria-hidden="true">arrow_back</mat-icon>Volver a pacientes</button>

      <header class="panel perfil">
        <div class="perfil-principal">
          <span class="avatar-grande" aria-hidden="true">{{ iniciales(p.nombre_completo) }}</span>
          <div class="perfil-texto">
            <p class="ceja">FICHA DEL PACIENTE</p>
            <h1>{{ p.nombre_completo }}</h1>
            <p class="chips-perfil">
              <span><mat-icon aria-hidden="true">badge</mat-icon>CI {{ p.cedula }}</span>
              <span><mat-icon aria-hidden="true">cake</mat-icon>{{ edad(p.fecha_nacimiento) }} · {{ f(p.fecha_nacimiento) }}</span>
              <span><mat-icon aria-hidden="true">wc</mat-icon>{{ sexo(p.sexo) }}</span>
              <span class="sangre"><mat-icon aria-hidden="true">bloodtype</mat-icon>{{ p.tipo_sangre ?? 'Sin grupo' }}</span>
            </p>
          </div>
          <div class="perfil-acciones">
            <button type="button" class="boton secundario" (click)="nuevaSolicitud()"><mat-icon aria-hidden="true">add_task</mat-icon>Nueva solicitud</button>
            @if (auth.rol() === 'MEDICO') {
              <button type="button" class="boton primario" (click)="nuevoTratamiento()"><mat-icon aria-hidden="true">medication</mat-icon>Nuevo tratamiento</button>
            }
          </div>
        </div>
        @if (p.alergias) {
          <div class="alergias" role="note"><mat-icon aria-hidden="true">warning</mat-icon><div><strong>Alergias</strong><span>{{ p.alergias }}</span></div></div>
        } @else {
          <div class="alergias ninguna"><mat-icon aria-hidden="true">verified_user</mat-icon><span>Sin alergias registradas</span></div>
        }
        <dl class="contacto">
          <div><dt><mat-icon aria-hidden="true">call</mat-icon>Teléfono</dt><dd>{{ p.telefono || '—' }}</dd></div>
          <div><dt><mat-icon aria-hidden="true">mail</mat-icon>Correo</dt><dd>{{ p.email || '—' }}</dd></div>
          <div><dt><mat-icon aria-hidden="true">home</mat-icon>Dirección</dt><dd>{{ p.direccion || '—' }}</dd></div>
          <div><dt><mat-icon aria-hidden="true">emergency</mat-icon>Contacto de emergencia</dt><dd>{{ p.contacto_emergencia || '—' }}</dd></div>
        </dl>
      </header>

      <div class="resumen">
        <button type="button" class="indicador" [class.activo]="pestana() === 'sol'" (click)="pestana.set('sol')">
          <span class="icono-indicador azul"><mat-icon aria-hidden="true">assignment</mat-icon></span>
          <div><span>Solicitudes</span><strong>{{ sols().length }}</strong><small>{{ solsPendientes() }} en curso</small></div></button>
        <button type="button" class="indicador" [class.activo]="pestana() === 'res'" (click)="pestana.set('res')">
          <span class="icono-indicador verde"><mat-icon aria-hidden="true">science</mat-icon></span>
          <div><span>Resultados</span><strong>{{ res().length }}</strong><small>{{ resPublicados() }} publicados</small></div></button>
        <button type="button" class="indicador" [class.activo]="pestana() === 'tra'" (click)="pestana.set('tra')">
          <span class="icono-indicador violeta"><mat-icon aria-hidden="true">medication</mat-icon></span>
          <div><span>Tratamientos</span><strong>{{ trs().length }}</strong><small>{{ trsActivos() }} activos</small></div></button>
      </div>

      <section class="panel">
        <div class="pestanas" role="tablist" aria-label="Historial del paciente">
          <button type="button" role="tab" [attr.aria-selected]="pestana() === 'sol'" [class.activa]="pestana() === 'sol'" (click)="pestana.set('sol')">Solicitudes <span>{{ sols().length }}</span></button>
          <button type="button" role="tab" [attr.aria-selected]="pestana() === 'res'" [class.activa]="pestana() === 'res'" (click)="pestana.set('res')">Resultados <span>{{ res().length }}</span></button>
          <button type="button" role="tab" [attr.aria-selected]="pestana() === 'tra'" [class.activa]="pestana() === 'tra'" (click)="pestana.set('tra')">Tratamientos <span>{{ trs().length }}</span></button>
        </div>

        @switch (pestana()) {
          @case ('sol') {
            @if (sols().length) {
              <div class="tabla-scroll" role="tabpanel"><table class="tabla-lab"><thead><tr><th scope="col">Solicitud</th><th scope="col">Exámenes</th><th scope="col" class="numero">Total</th><th scope="col">Fecha</th><th scope="col">Estado</th><th scope="col">Cita</th></tr></thead><tbody>
                @for (s of sols(); track s.solicitud_id) {
                  <tr class="clic" (click)="abrir(['/solicitudes', s.solicitud_id])">
                    <td><a class="codigo" [routerLink]="['/solicitudes', s.solicitud_id]" (click)="$event.stopPropagation()">{{ s.codigo }}</a>
                      @if (s.medico_solicitante) { <small>Dr(a). {{ s.medico_solicitante }}</small> }</td>
                    <td><div class="progreso-celda"><span class="barra-mini"><span [style.width.%]="s.total_examenes ? s.examenes_completados * 100 / s.total_examenes : 0"></span></span>
                      <small>{{ s.examenes_completados ?? 0 }} de {{ s.total_examenes }} completados</small></div></td>
                    <td class="numero monto">{{ d(s.total) }}</td><td class="fecha">{{ fh(s.created_at) }}</td>
                    <td><app-estado [valor]="s.estado" /></td><td>
                      @if (['PENDIENTE_PAGO', 'PAGADA'].includes(s.estado)) {
                        <button type="button" class="boton secundario compacto" [disabled]="abriendoVinculo()" (click)="$event.stopPropagation(); vincularCita(s)"><mat-icon aria-hidden="true">event</mat-icon>Gestionar cita</button>
                      }
                    </td></tr>
                }
              </tbody></table></div>
            } @else { <div class="vacio-ficha"><mat-icon aria-hidden="true">assignment</mat-icon><strong>Sin solicitudes</strong><span>Crea una con «Nueva solicitud».</span></div> }
          }
          @case ('res') {
            @if (res().length) {
              <div class="tabla-scroll" role="tabpanel"><table class="tabla-lab"><thead><tr><th scope="col">Examen</th><th scope="col">Solicitud</th><th scope="col">Fecha</th><th scope="col">Estado</th><th scope="col"><span class="oculto">Abrir</span></th></tr></thead><tbody>
                @for (r of res(); track r.resultado_id) {
                  <tr class="clic" (click)="abrir(['/resultados', r.resultado_id])">
                    <td class="principal"><a class="nombre" [routerLink]="['/resultados', r.resultado_id]" (click)="$event.stopPropagation()">{{ r.examen }}</a>
                      @if (r.categoria) { <small>{{ r.categoria }}</small> }</td>
                    <td><span class="codigo neutro">{{ r.solicitud_codigo }}</span></td><td class="fecha">{{ fh(r.fecha_resultado) }}</td>
                    <td><app-estado [valor]="r.estado" /></td><td class="flecha"><mat-icon aria-hidden="true">chevron_right</mat-icon></td></tr>
                }
              </tbody></table></div>
            } @else { <div class="vacio-ficha"><mat-icon aria-hidden="true">science</mat-icon><strong>Sin resultados</strong><span>Aparecerán cuando el laboratorio los registre.</span></div> }
          }
          @case ('tra') {
            @if (trs().length) {
              <div class="tabla-scroll" role="tabpanel"><table class="tabla-lab"><thead><tr><th scope="col">Diagnóstico</th><th scope="col">Médico</th><th scope="col">Inicio</th><th scope="col">Medicamentos</th><th scope="col">Estado</th><th scope="col"><span class="oculto">Abrir</span></th></tr></thead><tbody>
                @for (t of trs(); track t.tratamiento_id) {
                  <tr class="clic" (click)="abrir(['/tratamientos', t.tratamiento_id])">
                    <td class="principal"><a class="nombre" [routerLink]="['/tratamientos', t.tratamiento_id]" (click)="$event.stopPropagation()">{{ t.diagnostico }}</a>
                      @if (t.cie10) { <small>CIE-10 {{ t.cie10 }}</small> }</td>
                    <td>{{ t.medico }}<small>{{ t.especialidad }}</small></td><td class="fecha">{{ f(t.fecha_inicio) }}</td>
                    <td>{{ t.total_indicaciones }}</td>
                    <td><app-estado [valor]="t.estado" /></td><td class="flecha"><mat-icon aria-hidden="true">chevron_right</mat-icon></td></tr>
                }
              </tbody></table></div>
            } @else {
              <div class="vacio-ficha"><mat-icon aria-hidden="true">medication</mat-icon><strong>Sin tratamientos</strong>
                <span>{{ auth.rol() === 'MEDICO' ? 'Indica uno con «Nuevo tratamiento».' : 'El médico tratante los registrará aquí.' }}</span></div>
            }
          }
        }
      </section>
    </section>
    }`,
  styleUrls: ['./laboratorio.scss', './paciente-ficha.scss'],
})
export class PacienteFicha {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  protected p = signal<Json | null>(null);
  protected sols = signal<Json[]>([]);
  protected abriendoVinculo = signal(false);
  protected res = signal<Json[]>([]);
  protected trs = signal<Json[]>([]);
  protected f = fecha; protected fh = fechaHora; protected d = dinero;
  protected pestana = signal<'sol' | 'res' | 'tra'>('sol');
  protected solsPendientes = computed(() => this.sols().filter(s => !['COMPLETADA', 'ANULADA'].includes(s['estado'])).length);
  protected resPublicados = computed(() => this.res().filter(r => ['PUBLICADO', 'CORREGIDO'].includes(r['estado'])).length);
  protected trsActivos = computed(() => this.trs().filter(t => t['estado'] === 'ACTIVO').length);

  ngOnInit() { this.cargar(); }

  protected volver(): void { void this.router.navigate(['/pacientes']); }
  protected abrir(ruta: unknown[]): void { void this.router.navigate(ruta); }
  protected sexo(v: string): string { return ({ M: 'Masculino', F: 'Femenino', O: 'Otro' } as Record<string, string>)[v] ?? '—'; }
  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }
  protected edad(nacimiento: unknown): string {
    if (!nacimiento) return '—';
    const d = new Date(String(nacimiento).slice(0, 10) + 'T00:00:00');
    if (!Number.isFinite(d.getTime())) return '—';
    const hoy = new Date();
    let anos = hoy.getFullYear() - d.getFullYear();
    if (hoy.getMonth() < d.getMonth() || (hoy.getMonth() === d.getMonth() && hoy.getDate() < d.getDate())) anos--;
    return anos >= 0 ? anos + (anos === 1 ? ' año' : ' años') : '—';
  }

  async cargar() {
    try {
      const id = this.id();
      const [p, s, r, t] = await Promise.all([
        this.api.get(`/api/pacientes/${id}`), this.api.items('/api/solicitudes', { paciente_id: id }),
        this.api.items('/api/resultados', { paciente_id: id }), this.api.items('/api/tratamientos', { paciente_id: id }),
      ]);
      this.p.set(p); this.sols.set(s); this.res.set(r); this.trs.set(t);
    } catch (e) { this.api.fallo(e); }
  }

  async nuevaSolicitud() {
    const s = await firstValueFrom(this.dialog.open(DialogoSolicitud, {
      data: { pacienteId: Number(this.id()), pacienteNombre: this.p()!['nombre_completo'] }, maxWidth: '95vw' }).afterClosed());
    if (s) await this.router.navigate(['/solicitudes', s['solicitud_id']]);
  }

  async vincularCita(s: Json) {
    if (this.abriendoVinculo()) return;
    this.abriendoVinculo.set(true);
    try {
      const actual = await this.api.get(`/api/solicitudes/${s['solicitud_id']}`);
      await firstValueFrom(this.dialog.open(DialogoVinculoCita, {
        data: actual, width: '620px', maxWidth: '95vw',
      }).afterClosed());
      await this.cargar();
    } catch (e) { this.api.fallo(e); }
    finally { this.abriendoVinculo.set(false); }
  }

  async nuevoTratamiento() {
    const t = await firstValueFrom(this.dialog.open(DialogoTratamiento, {
      data: { pacienteId: Number(this.id()), pacienteNombre: this.p()!['nombre_completo'] }, panelClass: 'dialogo-personal-panel', width: '860px', maxWidth: '95vw', autoFocus: 'first-tabbable' }).afterClosed());
    if (t) await this.router.navigate(['/tratamientos', t['tratamiento_id']]);
  }
}
