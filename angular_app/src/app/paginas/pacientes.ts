import { HttpClient } from '@angular/common/http';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { API_BASE } from '../core/config';
import { ConsultaAuto, paginaVacia, parametros } from '../shared/consulta-auto';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { Component, DestroyRef, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatTabsModule } from '@angular/material/tabs';
import { firstValueFrom, Subject, debounceTime } from 'rxjs';
import { ApiService, Json, Pagina } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { EstadoComponent } from '../shared/componentes';
import { DialogoSolicitud, DialogoTratamiento } from '../shared/dialogos';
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
  protected buscar = '';
  private aplicado = '';
  protected pagina = signal(1);
  protected f = fecha;
  protected auto = new ConsultaAuto<Pagina, Json>(paginaVacia(), { buscar: '', page: 1, size: 25 },
    q => this.http.get<Pagina>(API_BASE + '/api/pacientes', { params: parametros(q) }),
    p => {
      const ultima = Math.max(1, Math.ceil(p.total / 25));
      if (this.pagina() > ultima) queueMicrotask(() => this.irPagina(ultima));
    });

  constructor() {
    this.cambios$.pipe(debounceTime(350), takeUntilDestroyed(this.destroyRef)).subscribe(() => {
      if (!validarCampos(this.campos, false)) return;
      this.aplicado = this.buscar.trim();
      this.pagina.set(1);
      this.auto.cambiar({ buscar: this.aplicado, page: 1, size: 25 });
    });
  }
  protected programar(): void {
    this.auto.cambiar(null);
    this.cambios$.next();
  }
  protected irPagina(n: number): void {
    if (!validarCampos(this.campos, false)) return;
    this.pagina.set(n);
    this.auto.cambiar({ buscar: this.aplicado, page: n, size: 25 });
  }
  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }
  protected sexo(v: string): string { return ({ M: 'Masculino', F: 'Femenino', O: 'Otro' } as Record<string, string>)[v] ?? '—'; }
}


@Component({
  imports: [RouterLink, MatCardModule, MatButtonModule, MatIconModule, MatTabsModule, MatProgressBarModule, EstadoComponent],
  template: `
    @if (!p()) { <mat-progress-bar mode="indeterminate" /> }
    @if (p(); as p) {
      <mat-card><mat-card-content>
        <h2>{{ p.nombre_completo }}</h2>
        <div class="datos">
          <span>CI {{ p.cedula }}</span><span>Nacimiento {{ f(p.fecha_nacimiento) }}</span><span>Sexo {{ p.sexo }}</span>
          <span>Sangre {{ p.tipo_sangre ?? '—' }}</span><span>Tel. {{ p.telefono ?? '—' }}</span><span>{{ p.email ?? '' }}</span>
        </div>
        @if (p.alergias) { <p class="alerta">Alergias: {{ p.alergias }}</p> }
        <div class="acciones">
          <button mat-flat-button (click)="nuevaSolicitud()"><mat-icon>add_task</mat-icon>Nueva solicitud de exámenes</button>
          @if (auth.rol() === 'MEDICO') {
            <button mat-flat-button (click)="nuevoTratamiento()"><mat-icon>medication</mat-icon>Nuevo tratamiento</button>
          }
        </div>
      </mat-card-content></mat-card>

      <mat-tab-group>
        <mat-tab [label]="'Solicitudes (' + sols().length + ')'">
          <table class="tabla"><tbody>
            @for (s of sols(); track s.solicitud_id) {
              <tr class="clic" [routerLink]="['/solicitudes', s.solicitud_id]">
                <td>{{ s.codigo }}</td><td>{{ s.total_examenes }} exámenes</td><td>{{ d(s.total) }}</td>
                <td>{{ fh(s.created_at) }}</td><td><app-estado [valor]="s.estado" /></td></tr>
            } @empty { <tr><td class="vacio">Sin solicitudes.</td></tr> }
          </tbody></table>
        </mat-tab>
        <mat-tab [label]="'Resultados (' + res().length + ')'">
          <table class="tabla"><tbody>
            @for (r of res(); track r.resultado_id) {
              <tr class="clic" [routerLink]="['/resultados', r.resultado_id]">
                <td>{{ r.examen }}</td><td>{{ r.solicitud_codigo }}</td><td>{{ fh(r.fecha_resultado) }}</td>
                <td><app-estado [valor]="r.estado" /></td></tr>
            } @empty { <tr><td class="vacio">Sin resultados.</td></tr> }
          </tbody></table>
        </mat-tab>
        <mat-tab [label]="'Tratamientos (' + trs().length + ')'">
          <table class="tabla"><tbody>
            @for (t of trs(); track t.tratamiento_id) {
              <tr class="clic" [routerLink]="['/tratamientos', t.tratamiento_id]">
                <td>{{ t.diagnostico }}</td><td>{{ t.medico }}</td><td>{{ f(t.fecha_inicio) }}</td>
                <td><app-estado [valor]="t.estado" /></td></tr>
            } @empty { <tr><td class="vacio">Sin tratamientos.</td></tr> }
          </tbody></table>
        </mat-tab>
      </mat-tab-group>
    }`,
  styles: `.datos { display: flex; gap: 24px; flex-wrap: wrap; } .alerta { color: var(--mat-sys-error); } mat-card { margin-bottom: 12px; }`,
})
export class PacienteFicha {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  protected p = signal<Json | null>(null);
  protected sols = signal<Json[]>([]);
  protected res = signal<Json[]>([]);
  protected trs = signal<Json[]>([]);
  protected f = fecha; protected fh = fechaHora; protected d = dinero;

  ngOnInit() { this.cargar(); }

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

  async nuevoTratamiento() {
    const t = await firstValueFrom(this.dialog.open(DialogoTratamiento, {
      data: { pacienteId: Number(this.id()), pacienteNombre: this.p()!['nombre_completo'] }, maxWidth: '95vw' }).afterClosed());
    if (t) await this.router.navigate(['/tratamientos', t['tratamiento_id']]);
  }
}
