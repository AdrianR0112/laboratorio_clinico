import { Component, computed, inject, input, signal } from '@angular/core';
import { Location } from '@angular/common';
import { Router, RouterLink } from '@angular/router';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { EstadoComponent } from '../shared/componentes';
import { DialogoConfirmar, DialogoSeguimiento, DialogoTexto, DialogoTratamiento } from '../shared/dialogos';
import { dinero, fecha, fechaHora, num } from '../shared/formato';


// ------------------------------------------------------------------ resultado
/** Posición de un valor numérico en su barra de referencia (la franja normal ocupa el 50 % central). */
interface Rango { pos: number; nivel: 'bajo' | 'normal' | 'alto'; }

@Component({
  imports: [RouterLink, MatIconModule, MatProgressBarModule, EstadoComponent],
  template: `
    @if (!r()) { <mat-progress-bar mode="indeterminate" aria-label="Cargando resultado" /> }
    @if (r(); as r) {
    <article class="revision" [class.con-acciones]="hayAcciones()">
      <button type="button" class="volver" (click)="volver()"><mat-icon aria-hidden="true">arrow_back</mat-icon>{{ textoVolver() }}</button>

      <header class="cabecera">
        <span class="icono" aria-hidden="true"><mat-icon>science</mat-icon></span>
        <div class="titulos">
          <p class="ceja">RESULTADO DE LABORATORIO{{ r.categoria ? ' · ' + r.categoria.toUpperCase() : '' }}</p>
          <h1>{{ r.examen }}</h1>
          <p class="meta">
            @if (r.examen_codigo) { <span class="chip">{{ r.examen_codigo }}</span> }
            <span>Solicitud <strong>{{ r.solicitud_codigo }}</strong></span><span class="punto">·</span>
            <span>Versión <strong>v{{ r.version }}</strong></span>
          </p>
        </div>
        <app-estado class="estado-grande" [valor]="r.estado" />
      </header>

      @if (borrador()) {
        <div class="aviso ambar" role="status"><mat-icon aria-hidden="true">pending_actions</mat-icon>
          <div><strong>Pendiente de validación</strong><span>Revisa los valores antes de publicarlo. El paciente todavía no puede verlo.</span></div></div>
      } @else if (publicado()) {
        <div class="aviso verde" role="status"><mat-icon aria-hidden="true">verified</mat-icon>
          <div><strong>{{ r.estado === 'CORREGIDO' ? 'Resultado corregido y publicado' : 'Resultado publicado' }}</strong>
          <span>Disponible para el paciente desde {{ fh(r.fecha_validacion) }}.</span></div></div>
      }

      <div class="cuerpo">
        <div class="principal">
          <section class="panel" aria-labelledby="titulo-valores">
            <div class="panel-titulo">
              <div><h2 id="titulo-valores">Valores</h2><p>{{ r.valores.length }} {{ r.valores.length === 1 ? 'parámetro' : 'parámetros' }} analizados</p></div>
              @if (fueraDeRango() > 0) {
                <span class="pastilla roja"><mat-icon aria-hidden="true">warning</mat-icon>{{ fueraDeRango() }} fuera de rango</span>
              } @else {
                <span class="pastilla verde"><mat-icon aria-hidden="true">check_circle</mat-icon>Todos dentro de rango</span>
              }
            </div>
            <ul class="valores">
              @for (v of r.valores; track v.parametro_id) {
                <li class="valor" [class.fuera]="v.fuera_rango">
                  <div class="valor-nombre"><strong>{{ v.parametro }}</strong>
                    <small>Referencia: {{ referencia(v) }}{{ v.unidad ? ' ' + v.unidad : '' }}</small></div>
                  <div class="valor-dato">
                    <span class="numero">{{ mostrar(v) }}</span>@if (v.unidad) { <span class="unidad">{{ v.unidad }}</span> }
                    @if (rango(v); as g) {
                      @if (g.nivel !== 'normal') { <span class="nivel" [class]="'nivel ' + g.nivel">
                        <mat-icon aria-hidden="true">{{ g.nivel === 'alto' ? 'arrow_upward' : 'arrow_downward' }}</mat-icon>{{ g.nivel === 'alto' ? 'Alto' : 'Bajo' }}</span> }
                    } @else if (v.fuera_rango) { <span class="nivel alto"><mat-icon aria-hidden="true">priority_high</mat-icon>Anormal</span> }
                  </div>
                  @if (rango(v); as g) {
                    <div class="barra" role="img" [attr.aria-label]="v.parametro + ': ' + mostrar(v) + ', referencia ' + referencia(v)">
                      <span class="franja"></span>
                      <span class="marca" [class]="'marca ' + g.nivel" [style.left.%]="g.pos"></span>
                      <span class="limite izq">{{ num(v.valor_min) }}</span><span class="limite der">{{ num(v.valor_max) }}</span>
                    </div>
                  }
                </li>
              }
            </ul>
          </section>

          <section class="panel" aria-labelledby="titulo-conclusion">
            <div class="panel-titulo"><div><h2 id="titulo-conclusion">Conclusión del laboratorio</h2></div></div>
            <p class="texto">{{ r.conclusion || 'Sin conclusión registrada.' }}</p>
          </section>

          <section class="panel" aria-labelledby="titulo-observaciones">
            <div class="panel-titulo">
              <div><h2 id="titulo-observaciones">Observaciones del médico tratante</h2>
                <p>{{ publicado() ? 'Interpretación clínica sobre el resultado publicado.' : 'Disponibles cuando el resultado se publique.' }}</p></div>
              @if (auth.rol() === 'MEDICO' && publicado()) {
                <button type="button" class="boton secundario" (click)="observar()"><mat-icon aria-hidden="true">add_comment</mat-icon>Agregar observación</button>
              }
            </div>
            @if (r.observaciones.length) {
              <ul class="observaciones">
                @for (o of r.observaciones; track o.id) {
                  <li><span class="avatar" aria-hidden="true">{{ iniciales(o.medico) }}</span>
                    <div><p class="obs-cabecera"><strong>{{ o.medico }}</strong><span>{{ fh(o.fecha) }}</span></p><p class="texto">{{ o.observacion }}</p></div></li>
                }
              </ul>
            } @else { <p class="vacio"><mat-icon aria-hidden="true">chat_bubble_outline</mat-icon>Sin observaciones.</p> }
          </section>
        </div>

        <aside class="lateral" aria-label="Información del paciente y trazabilidad">
          <section class="panel tarjeta">
            <h2>Paciente</h2>
            <div class="persona"><span class="avatar grande" aria-hidden="true">{{ iniciales(r.paciente) }}</span>
              <div><a class="nombre" [routerLink]="['/pacientes', r.paciente_id]">{{ r.paciente }}</a><small>CI {{ r.cedula }}</small></div></div>
            <dl class="datos">
              <div><dt>Edad</dt><dd>{{ edad(r.fecha_nacimiento) }}</dd></div>
              <div><dt>Sexo</dt><dd>{{ sexo(r.sexo) }}</dd></div>
              <div><dt>Médico solicitante</dt><dd>{{ r.medico_solicitante ?? 'No indicado' }}</dd></div>
            </dl>
          </section>

          <section class="panel tarjeta">
            <h2>Muestra</h2>
            <dl class="datos">
              <div><dt>Código</dt><dd><span class="chip">{{ r.codigo_muestra ?? '—' }}</span></dd></div>
              <div><dt>Tomada</dt><dd>{{ fh(r.fecha_toma_muestra) }}</dd></div>
              <div><dt>Solicitud</dt><dd><a class="enlace" [routerLink]="['/solicitudes', r.solicitud_id]">{{ r.solicitud_codigo }}</a></dd></div>
            </dl>
          </section>

          <section class="panel tarjeta">
            <h2>Trazabilidad</h2>
            <ol class="linea">
              <li class="hecho"><span class="punto-linea"></span><div><strong>Muestra tomada</strong><small>{{ fh(r.fecha_toma_muestra) }}</small></div></li>
              <li class="hecho"><span class="punto-linea"></span><div><strong>Resultado registrado</strong><small>{{ r.laboratorista }} · {{ fh(r.fecha_resultado) }}</small></div></li>
              <li [class.hecho]="publicado()" [class.actual]="borrador()"><span class="punto-linea"></span>
                <div><strong>{{ publicado() ? 'Validado y publicado' : 'Pendiente de validación' }}</strong>
                  <small>{{ publicado() ? r.validado_por + ' · ' + fh(r.fecha_validacion) : 'Aún no visible para el paciente' }}</small></div></li>
            </ol>
          </section>
        </aside>
      </div>

      @if (hayAcciones()) {
        <footer class="acciones" aria-label="Acciones del resultado">
          <button type="button" class="boton secundario" (click)="pdf()"><mat-icon aria-hidden="true">picture_as_pdf</mat-icon>Descargar PDF</button>
          <span class="espacio"></span>
          @if (auth.rol() === 'LABORATORISTA' && borrador()) {
            <a class="boton secundario" [routerLink]="['/laboratorio/resultado', r.detalle_id]" [queryParams]="{ tipo: r.tipo_examen_id, resultado: r.resultado_id }"><mat-icon aria-hidden="true">edit</mat-icon>Editar valores</a>
            <button type="button" class="boton primario" (click)="validar()"><mat-icon aria-hidden="true">verified</mat-icon>Validar y publicar</button>
          }
          @if (auth.rol() === 'LABORATORISTA' && publicado()) {
            <a class="boton secundario" [routerLink]="['/laboratorio/resultado', r.detalle_id]" [queryParams]="{ tipo: r.tipo_examen_id, resultado: r.resultado_id, correccion: 1 }"><mat-icon aria-hidden="true">edit_note</mat-icon>Corregir resultado</a>
          }
          @if (auth.rol() === 'MEDICO' && publicado()) {
            <button type="button" class="boton primario" (click)="tratamiento()"><mat-icon aria-hidden="true">medication</mat-icon>Indicar tratamiento</button>
          }
        </footer>
      }
    </article>
    }`,
  styleUrl: './resultado-detalle.scss',
})
export class ResultadoDetalle {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  private location = inject(Location);
  protected r = signal<Json | null>(null);
  private etag: string | null = null;
  protected fh = fechaHora;
  protected num = num;

  ngOnInit() { this.cargar(); }
  protected publicado = () => ['PUBLICADO', 'CORREGIDO'].includes(this.r()?.['estado']);
  protected borrador = () => this.r()?.['estado'] === 'BORRADOR';
  protected fueraDeRango = () => (this.r()?.['valores'] ?? []).filter((v: Json) => v['fuera_rango']).length;
  protected hayAcciones = () => !!this.r();
  protected textoVolver = () => this.auth.rol() === 'LABORATORISTA' && this.borrador() ? 'Volver a Por validar' : 'Volver';

  protected volver(): void {
    if (this.auth.rol() === 'LABORATORISTA' && this.borrador()) void this.router.navigate(['/laboratorio/validar']);
    else this.location.back();
  }

  protected mostrar(v: Json): string {
    return v['valor_numerico'] !== null && v['valor_numerico'] !== undefined ? num(v['valor_numerico']) : (v['valor_texto'] ?? '—');
  }
  protected referencia(v: Json): string {
    if (v['valor_min'] !== null && v['valor_max'] !== null) return num(v['valor_min']) + ' – ' + num(v['valor_max']);
    if (v['valor_min'] !== null) return '≥ ' + num(v['valor_min']);
    if (v['valor_max'] !== null) return '≤ ' + num(v['valor_max']);
    return v['referencia_texto'] ?? '—';
  }
  /** Barra solo si hay valor numérico y ambos límites; el rango normal ocupa del 25 % al 75 %. */
  protected rango(v: Json): Rango | null {
    const x = v['valor_numerico'], min = v['valor_min'], max = v['valor_max'];
    if (x === null || x === undefined || min === null || max === null || Number(max) <= Number(min)) return null;
    const n = Number(x), a = Number(min), b = Number(max), ancho = b - a;
    const pos = Math.min(98, Math.max(2, 25 + ((n - a) / ancho) * 50));
    return { pos, nivel: n < a ? 'bajo' : n > b ? 'alto' : 'normal' };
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
  protected sexo(v: unknown): string { return ({ M: 'Masculino', F: 'Femenino', O: 'Otro' } as Record<string, string>)[String(v)] ?? '—'; }
  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }

  async cargar() {
    try { const x = await this.api.getEtag(`/api/resultados/${this.id()}`); this.etag = x.etag; this.r.set(x.datos); }
    catch (e) { this.api.fallo(e); }
  }

  async pdf() {
    await this.api.ejecutar(() => this.api.descargar(`/api/resultados/${this.id()}/pdf`, `resultado_${this.r()!['solicitud_codigo']}_${this.id()}.pdf`));
  }

  /** Publicación con control optimista: si otro usuario modificó el resultado, la API responde 409. */
  async validar() {
    const fuera = this.fueraDeRango();
    const ok = await firstValueFrom(this.dialog.open(DialogoConfirmar, {
      data: { titulo: 'Validar y publicar', accion: 'Publicar',
        mensaje: (fuera ? `Este resultado tiene ${fuera} ${fuera === 1 ? 'valor' : 'valores'} fuera de rango. ` : '') +
          'El paciente podrá ver el resultado y recibirá una notificación.' },
    }).afterClosed());
    if (!ok) return;
    const publicado = await this.api.ejecutar(() => this.api.post(`/api/resultados/${this.id()}/validar`, {}, { ifMatch: this.etag }), 'Resultado publicado');
    // Como en la bandeja de verificación de un LIS: tras publicar se continúa con el siguiente pendiente.
    if (publicado) await this.router.navigate(['/laboratorio/validar']);
    else await this.cargar();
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
      data: { pacienteId: r['paciente_id'], pacienteNombre: r['paciente'], solicitudId: r['solicitud_id'] }, panelClass: 'dialogo-personal-panel', width: '860px', maxWidth: '95vw', autoFocus: 'first-tabbable' }).afterClosed());
    if (t) await this.router.navigate(['/tratamientos', t['tratamiento_id']]);
  }
}

// ------------------------------------------------------------------ tratamiento
@Component({
  imports: [RouterLink, MatIconModule, MatProgressBarModule, EstadoComponent],
  template: `
    @if (!t()) { <mat-progress-bar mode="indeterminate" aria-label="Cargando tratamiento" /> }
    @if (t(); as t) {
    <article class="revision">
      <button type="button" class="volver" (click)="volver()"><mat-icon aria-hidden="true">arrow_back</mat-icon>Volver</button>

      <header class="cabecera">
        <span class="icono" aria-hidden="true"><mat-icon>medication</mat-icon></span>
        <div class="titulos">
          <p class="ceja">TRATAMIENTO{{ t.cie10 ? ' · CIE-10 ' + t.cie10 : '' }}</p>
          <h1>{{ t.diagnostico }}</h1>
          <p class="meta">
            <span>Inicio <strong>{{ f(t.fecha_inicio) }}</strong></span><span class="punto">·</span>
            <span>Fin <strong>{{ t.fecha_fin ? f(t.fecha_fin) : 'En curso' }}</strong></span>
            @if (t.ultima_evolucion) { <span class="punto">·</span><span>Última evolución <strong>{{ evolucion(t.ultima_evolucion) }}</strong></span> }
          </p>
        </div>
        <app-estado class="estado-grande" [valor]="t.estado" />
      </header>

      @if (auth.rol() === 'MEDICO' && t.estado === 'ACTIVO' && !t.puede_editar) {
        <div class="aviso azul" role="note"><mat-icon aria-hidden="true">visibility</mat-icon>
          <div><strong>Solo consulta</strong><span>Este tratamiento lo indicó {{ t.medico }}. Solo su médico tratante puede registrar controles, editarlo o eliminarlo.</span></div></div>
      }
      @if (t.estado === 'FINALIZADO') {
        <div class="aviso verde" role="status"><mat-icon aria-hidden="true">task_alt</mat-icon>
          <div><strong>Tratamiento finalizado</strong><span>Ya no admite cambios ni controles nuevos.</span></div></div>
      } @else if (t.estado === 'SUSPENDIDO') {
        <div class="aviso ambar" role="status"><mat-icon aria-hidden="true">pause_circle</mat-icon>
          <div><strong>Tratamiento suspendido</strong><span>Ya no admite cambios ni controles nuevos.</span></div></div>
      }

      <div class="cuerpo">
        <div class="principal">
          <section class="panel" aria-labelledby="titulo-plan">
            <div class="panel-titulo"><div><h2 id="titulo-plan">Plan terapéutico</h2></div></div>
            <p class="texto">{{ t.descripcion || 'Sin plan registrado.' }}</p>
          </section>

          <section class="panel" aria-labelledby="titulo-medicamentos">
            <div class="panel-titulo"><div><h2 id="titulo-medicamentos">Medicamentos</h2>
              <p>{{ t.indicaciones.length }} {{ t.indicaciones.length === 1 ? 'medicamento indicado' : 'medicamentos indicados' }}</p></div></div>
            @if (t.indicaciones.length) {
              <ul class="medicamentos">
                @for (i of t.indicaciones; track i.id) {
                  <li><span class="pildora" aria-hidden="true"><mat-icon>medication_liquid</mat-icon></span>
                    <div><strong>{{ i.medicamento }}</strong>
                      <p class="chips"><span>{{ i.dosis }}</span><span>{{ i.frecuencia }}</span><span>{{ via(i.via) }}</span>
                        @if (i.duracion_dias) { <span>{{ i.duracion_dias }} {{ i.duracion_dias === 1 ? 'día' : 'días' }}</span> }</p>
                      @if (i.indicaciones) { <small>{{ i.indicaciones }}</small> }</div></li>
                }
              </ul>
            } @else { <p class="vacio"><mat-icon aria-hidden="true">vaccines</mat-icon>Sin medicamentos indicados.</p> }
          </section>

          <section class="panel" aria-labelledby="titulo-seguimiento">
            <div class="panel-titulo">
              <div><h2 id="titulo-seguimiento">Seguimiento</h2><p>Controles de evolución del paciente.</p></div>
              @if (t.puede_seguimiento) {
                <button type="button" class="boton secundario" (click)="seguimiento()" [disabled]="ocupado()"><mat-icon aria-hidden="true">add</mat-icon>Registrar control</button>
              }
            </div>
            @if (t.seguimientos.length) {
              <ol class="linea controles">
                @for (s of t.seguimientos; track s.id) {
                  <li class="hecho"><span class="punto-linea"></span>
                    <div><p class="obs-cabecera"><app-estado [valor]="s.evolucion" /><span>{{ s.medico }} · {{ fh(s.fecha) }}</span></p>
                      <p class="texto">{{ s.nota }}</p></div></li>
                }
              </ol>
            } @else { <p class="vacio"><mat-icon aria-hidden="true">monitor_heart</mat-icon>Sin controles registrados.</p> }
          </section>
        </div>

        <aside class="lateral" aria-label="Paciente y médico">
          <section class="panel tarjeta">
            <h2>Paciente</h2>
            <div class="persona"><span class="avatar grande" aria-hidden="true">{{ iniciales(t.paciente) }}</span>
              <div><a class="nombre" [routerLink]="['/pacientes', t.paciente_id]">{{ t.paciente }}</a><small>CI {{ t.cedula }}</small></div></div>
          </section>
          <section class="panel tarjeta">
            <h2>Médico tratante</h2>
            <div class="persona"><span class="avatar grande" aria-hidden="true">{{ iniciales(t.medico) }}</span>
              <div><strong class="nombre">{{ t.medico }}</strong><small>{{ t.especialidad }}</small></div></div>
            @if (t.solicitud_id) {
              <dl class="datos"><div><dt>Origen</dt><dd><a class="enlace" [routerLink]="['/solicitudes', t.solicitud_id]">Solicitud de exámenes</a></dd></div></dl>
            }
          </section>
        </aside>
      </div>

      @if (t.puede_editar) {
        <footer class="acciones" aria-label="Acciones del tratamiento">
          <button type="button" class="boton peligro" (click)="eliminar()" [disabled]="ocupado() || !t.puede_eliminar"
            [attr.title]="t.puede_eliminar ? null : 'Tiene controles de seguimiento: suspéndalo o finalícelo con un control.'">
            <mat-icon aria-hidden="true">delete_outline</mat-icon>Eliminar</button>
          @if (!t.puede_eliminar) { <span class="nota-accion">No se puede eliminar porque ya tiene controles.</span> }
          <span class="espacio"></span>
          <button type="button" class="boton primario" (click)="editar()" [disabled]="ocupado()"><mat-icon aria-hidden="true">edit</mat-icon>Editar tratamiento</button>
        </footer>
      }
    </article>
    }`,
  styleUrls: ['./resultado-detalle.scss', './tratamiento-detalle.scss'],
})
export class TratamientoDetalle {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  private router = inject(Router);
  private location = inject(Location);
  protected t = signal<Json | null>(null);
  protected ocupado = signal(false);
  private etag: string | null = null;
  protected f = fecha; protected fh = fechaHora;

  ngOnInit() { this.cargar(); }
  async cargar() {
    try { const x = await this.api.getEtag(`/api/tratamientos/${this.id()}`); this.etag = x.etag; this.t.set(x.datos); }
    catch (e) { this.api.fallo(e); }
  }

  protected volver(): void { this.location.back(); }
  protected via(v: string): string {
    return ({ ORAL: 'Oral', INTRAVENOSA: 'Intravenosa', INTRAMUSCULAR: 'Intramuscular', SUBCUTANEA: 'Subcutánea',
      TOPICA: 'Tópica', INHALATORIA: 'Inhalatoria', OTRA: 'Otra' } as Record<string, string>)[v] ?? v;
  }
  protected evolucion(v: string): string {
    return ({ MEJORA: 'Mejora', ESTABLE: 'Estable', EMPEORA: 'Empeora', ALTA: 'Alta' } as Record<string, string>)[v] ?? v;
  }
  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }

  async seguimiento() {
    if (this.ocupado() || !this.t()?.['puede_seguimiento']) return;
    const d = await firstValueFrom(this.dialog.open(DialogoSeguimiento).afterClosed());
    if (!d) return;
    this.ocupado.set(true);
    await this.api.ejecutar(() => this.api.post(`/api/tratamientos/${this.id()}/seguimientos`, d), 'Seguimiento registrado');
    this.ocupado.set(false);
    await this.cargar();
  }

  async editar() {
    const t = this.t();
    if (!t || this.ocupado()) return;
    const r = await firstValueFrom(this.dialog.open(DialogoTratamiento, {
      data: { pacienteId: t['paciente_id'], pacienteNombre: t['paciente'], tratamiento: t, etag: this.etag },
      panelClass: 'dialogo-personal-panel', width: '860px', maxWidth: '95vw', autoFocus: 'first-tabbable',
    }).afterClosed());
    if (r) await this.cargar();
  }

  /** Eliminación con control optimista: si otro usuario lo cambió, la API responde 409 y se recarga. */
  async eliminar() {
    const t = this.t();
    if (!t || this.ocupado() || !t['puede_eliminar']) return;
    const ok = await firstValueFrom(this.dialog.open(DialogoConfirmar, { data: {
      titulo: 'Eliminar tratamiento', accion: 'Eliminar',
      mensaje: `Se eliminará «${t['diagnostico']}» con sus medicamentos. El paciente dejará de verlo en su portal. ` +
        'Usa esta opción solo si se registró por error; la eliminación queda en la auditoría.',
    } }).afterClosed());
    if (!ok) return;
    this.ocupado.set(true);
    const eliminado = await this.api.ejecutar(
      () => this.api.enviarEtag('DELETE', `/api/tratamientos/${this.id()}`, null, this.etag), 'Tratamiento eliminado');
    this.ocupado.set(false);
    if (eliminado) await this.router.navigate(['/pacientes', t['paciente_id']]);
    else await this.cargar();
  }
}

// ------------------------------------------------------------------ solicitud
interface Etapa { titulo: string; detalle: string; estado: 'hecho' | 'actual' | 'pendiente'; }

@Component({
  imports: [RouterLink, MatIconModule, MatProgressBarModule, EstadoComponent],
  template: `
    @if (!s()) { <mat-progress-bar mode="indeterminate" aria-label="Cargando solicitud" /> }
    @if (s(); as s) {
    <article class="revision">
      <button type="button" class="volver" (click)="volver()"><mat-icon aria-hidden="true">arrow_back</mat-icon>Volver</button>

      <header class="cabecera">
        <span class="icono" aria-hidden="true"><mat-icon>assignment</mat-icon></span>
        <div class="titulos">
          <p class="ceja">SOLICITUD DE EXÁMENES</p>
          <h1>{{ s.codigo }}</h1>
          <p class="meta">
            <span>Creada <strong>{{ fh(s.created_at) }}</strong></span><span class="punto">·</span>
            <span><strong>{{ s.total_examenes }}</strong> {{ s.total_examenes === 1 ? 'examen' : 'exámenes' }}</span><span class="punto">·</span>
            <span>Total <strong>{{ d(s.total) }}</strong></span>
          </p>
        </div>
        <app-estado class="estado-grande" [valor]="s.estado" />
      </header>

      @if (s.estado === 'ANULADA') {
        <div class="aviso rojo" role="status"><mat-icon aria-hidden="true">block</mat-icon>
          <div><strong>Solicitud anulada</strong><span>No se procesarán sus exámenes.</span></div></div>
      } @else {
        <ol class="etapas" aria-label="Avance de la solicitud">
          @for (e of etapas(); track e.titulo; let n = $index) {
            <li [class]="e.estado"><span class="marca-etapa">@if (e.estado === 'hecho') { <mat-icon aria-hidden="true">check</mat-icon> } @else { {{ n + 1 }} }</span>
              <div><strong>{{ e.titulo }}</strong><small>{{ e.detalle }}</small></div></li>
          }
        </ol>
      }

      <div class="cuerpo">
        <div class="principal">
          <section class="panel" aria-labelledby="titulo-examenes">
            <div class="panel-titulo">
              <div><h2 id="titulo-examenes">Exámenes</h2><p>{{ s.examenes_completados ?? 0 }} de {{ s.total_examenes }} con resultado publicado</p></div>
            </div>
            <ul class="lista-filas">
              @for (e of s.examenes; track e.detalle_id) {
                <li>
                  <span class="icono-fila azul" aria-hidden="true"><mat-icon>science</mat-icon></span>
                  <div class="fila-texto"><strong>{{ e.nombre }}</strong>
                    <small>{{ e.codigo }}@if (e.codigo_muestra) { · Muestra <b>{{ e.codigo_muestra }}</b>@if (e.fecha_toma_muestra) { · {{ fh(e.fecha_toma_muestra) }} } } @else { · Sin muestra }</small></div>
                  <span class="monto-fila">{{ d(e.precio_unitario) }}</span>
                  <app-estado [valor]="e.estado_resultado ?? e.estado" />
                  @if (e.resultado_id) {
                    <a class="boton secundario compacto" [routerLink]="['/resultados', e.resultado_id]"><mat-icon aria-hidden="true">visibility</mat-icon>Ver resultado</a>
                  } @else { <span class="sin-accion">—</span> }
                </li>
              }
            </ul>
            <div class="pie-total"><span>Total de la solicitud</span><strong>{{ d(s.total) }}</strong></div>
          </section>

          @if (s.estado === 'PENDIENTE_PAGO' && auth.rol() === 'LABORATORISTA') {
            <section class="panel" aria-labelledby="titulo-cobro">
              <div class="panel-titulo"><div><h2 id="titulo-cobro">Cobro en ventanilla</h2><p>Registra el pago presencial y su comprobante.</p></div></div>
              <div class="metodos-cobro">
                @for (m of metodosCobro; track m.valor) {
                  <button type="button" class="metodo-cobro" (click)="cobrar(m.valor)"><mat-icon aria-hidden="true">{{ m.icono }}</mat-icon>{{ m.texto }}</button>
                }
              </div>
            </section>
          }

          <section class="panel" aria-labelledby="titulo-pagos">
            <div class="panel-titulo"><div><h2 id="titulo-pagos">Pagos</h2><p>Intentos de pago registrados para esta solicitud.</p></div></div>
            @if (s.pagos.length) {
              <ul class="lista-filas">
                @for (p of s.pagos; track p.pago_id) {
                  <li [class.fallido]="['RECHAZADO', 'EXPIRADO'].includes(p.estado)">
                    <span class="icono-fila" [class]="'icono-fila ' + colorPago(p.estado)" aria-hidden="true"><mat-icon>{{ iconoMetodo(p.metodo) }}</mat-icon></span>
                    <div class="fila-texto"><strong>{{ metodo(p.metodo) }} <span class="codigo-pago">{{ p.codigo }}</span></strong>
                      <small>{{ fh(p.created_at) }}@if (p.referencia_externa) { · Ref. {{ p.referencia_externa }} }</small>
                      @if (p.motivo_rechazo) { <small class="motivo"><mat-icon aria-hidden="true">info</mat-icon>{{ p.motivo_rechazo }}</small> }</div>
                    <span class="monto-fila">{{ d(p.monto) }}</span>
                    <app-estado [valor]="p.estado" />
                  </li>
                }
              </ul>
            } @else { <p class="vacio"><mat-icon aria-hidden="true">payments</mat-icon>Sin pagos registrados.</p> }
          </section>
        </div>

        <aside class="lateral" aria-label="Paciente y datos de la solicitud">
          <section class="panel tarjeta">
            <h2>Paciente</h2>
            <div class="persona"><span class="avatar grande" aria-hidden="true">{{ iniciales(s.paciente) }}</span>
              <div><a class="nombre" [routerLink]="['/pacientes', s.paciente_id]">{{ s.paciente }}</a><small>CI {{ s.cedula }}</small></div></div>
          </section>
          <section class="panel tarjeta">
            <h2>Resumen</h2>
            <dl class="datos">
              <div><dt>Médico solicitante</dt><dd>{{ s.medico_solicitante?.trim() || 'Pedida por el paciente' }}</dd></div>
              <div><dt>Cita gratuita</dt><dd>@if (s.cita) { {{ s.cita.codigo }} · {{ s.cita.fecha }} {{ s.cita.hora_inicio?.slice(0, 5) }} } @else { Sin vínculo }<br><a class="enlace" [routerLink]="['/pacientes', s.paciente_id]">Gestionar desde la ficha</a></dd></div>
              <div><dt>Exámenes</dt><dd>{{ s.total_examenes }}</dd></div>
              <div><dt>Con resultado</dt><dd>{{ s.examenes_completados ?? 0 }} / {{ s.total_examenes }}</dd></div>
              <div><dt>Último pago</dt><dd>{{ s.ultimo_estado_pago ? texto(s.ultimo_estado_pago) : 'Sin pagos' }}</dd></div>
              <div class="total-lateral"><dt>Total</dt><dd>{{ d(s.total) }}</dd></div>
            </dl>
          </section>
        </aside>
      </div>
    </article>
    }`,
  styleUrls: ['./resultado-detalle.scss', './tratamiento-detalle.scss', './solicitud-detalle.scss'],
})
export class SolicitudDetalle {
  readonly id = input.required<string>();
  protected api = inject(ApiService);
  protected auth = inject(AuthService);
  private dialog = inject(MatDialog);
  private location = inject(Location);
  protected s = signal<Json | null>(null);
  protected fh = fechaHora; protected d = dinero;
  protected metodosCobro = [
    { valor: 'EFECTIVO', texto: 'Efectivo', icono: 'payments' },
    { valor: 'TRANSFERENCIA', texto: 'Transferencia', icono: 'account_balance' },
    { valor: 'QR', texto: 'Código QR', icono: 'qr_code_2' },
  ];

  /** Etapas: pago → toma de muestras → resultados → completada. */
  protected etapas = computed<Etapa[]>(() => {
    const s = this.s();
    if (!s) return [];
    const exs: Json[] = s['examenes'] ?? [];
    const total = exs.length;
    const conMuestra = exs.filter(e => e['codigo_muestra']).length;
    const listos = Number(s['examenes_completados'] ?? 0);
    const pagada = !['PENDIENTE_PAGO', 'ANULADA'].includes(s['estado']);
    const completa = s['estado'] === 'COMPLETADA';
    const paso = (hecho: boolean, actual: boolean): Etapa['estado'] => (hecho ? 'hecho' : actual ? 'actual' : 'pendiente');
    return [
      { titulo: 'Pago', detalle: pagada ? 'Confirmado' : 'Pendiente de pago', estado: paso(pagada, !pagada) },
      { titulo: 'Toma de muestras', detalle: `${conMuestra} de ${total}`, estado: paso(pagada && conMuestra === total && total > 0, pagada && conMuestra < total) },
      { titulo: 'Resultados', detalle: `${listos} de ${total} publicados`, estado: paso(completa || (total > 0 && listos === total), pagada && conMuestra === total && listos < total) },
      { titulo: 'Completada', detalle: completa ? 'Todos los resultados listos' : 'En proceso', estado: paso(completa, false) },
    ];
  });

  ngOnInit() { this.cargar(); }
  async cargar() { try { this.s.set(await this.api.get(`/api/solicitudes/${this.id()}`)); } catch (e) { this.api.fallo(e); } }

  protected volver(): void { this.location.back(); }
  protected texto(v: string): string { return String(v ?? '').replaceAll('_', ' ').toLowerCase().replace(/^./, c => c.toUpperCase()); }
  protected metodo(m: string): string {
    return ({ PAYPAL_SANDBOX: 'PayPal', TRANSFERENCIA: 'Transferencia', QR: 'Código QR', EFECTIVO: 'Efectivo' } as Record<string, string>)[m] ?? m;
  }
  protected iconoMetodo(m: string): string {
    return ({ PAYPAL_SANDBOX: 'credit_card', TRANSFERENCIA: 'account_balance', QR: 'qr_code_2', EFECTIVO: 'payments' } as Record<string, string>)[m] ?? 'payments';
  }
  protected colorPago(e: string): string {
    return e === 'APROBADO' ? 'verde' : ['RECHAZADO', 'EXPIRADO'].includes(e) ? 'rojo' : 'ambar';
  }
  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }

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
