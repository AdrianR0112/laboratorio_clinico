import { Component, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatTabsModule } from '@angular/material/tabs';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { EstadoComponent } from '../shared/componentes';
import { DialogoSolicitud, DialogoTratamiento } from '../shared/dialogos';
import { dinero, fecha, fechaHora } from '../shared/formato';

@Component({
  imports: [FormsModule, RouterLink, MatFormFieldModule, MatInputModule, MatIconModule, MatProgressBarModule],
  template: `
    <h2>Pacientes</h2>
    <mat-form-field class="full"><mat-label>Buscar por cédula o nombre</mat-label>
      <mat-icon matPrefix>search</mat-icon>
      <input matInput [(ngModel)]="buscar" (input)="programar()"></mat-form-field>
    @if (cargando()) { <mat-progress-bar mode="indeterminate" /> }
    <table class="tabla">
      <thead><tr><th>Paciente</th><th>Cédula</th><th>Nacimiento</th><th>Sexo</th><th>Sangre</th><th>Teléfono</th></tr></thead>
      <tbody>
        @for (p of items(); track p.id) {
          <tr class="clic" [routerLink]="['/pacientes', p.id]">
            <td>{{ p.nombre_completo }}</td><td>{{ p.cedula }}</td><td>{{ f(p.fecha_nacimiento) }}</td>
            <td>{{ p.sexo }}</td><td>{{ p.tipo_sangre ?? '—' }}</td><td>{{ p.telefono ?? '—' }}</td>
          </tr>
        } @empty { <tr><td colspan="6" class="vacio">Sin coincidencias.</td></tr> }
      </tbody>
    </table>`,
  styles: `.full { width: 100%; }`,
})
export class Pacientes {
  private api = inject(ApiService);
  protected buscar = '';
  protected items = signal<Json[]>([]);
  protected cargando = signal(false);
  protected f = fecha;
  private timer: any;
  constructor() { this.cargar(); }
  programar() { clearTimeout(this.timer); this.timer = setTimeout(() => this.cargar(), 350); }
  async cargar() {
    this.cargando.set(true);
    try { this.items.set(await this.api.items('/api/pacientes', { buscar: this.buscar.trim(), size: 50 })); } catch (e) { this.api.fallo(e); }
    this.cargando.set(false);
  }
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
