import { Component, QueryList, ViewChildren, inject, input, signal } from '@angular/core';
import { Location } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { ApiService, Json } from '../core/api.service';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { num } from '../shared/formato';

/** Estado de un parámetro mientras se escribe. */
type Nivel = 'vacio' | 'normal' | 'bajo' | 'alto' | 'anormal';

/**
 * Ingreso de resultados generado a partir de los parámetros del examen. Marca en vivo los valores fuera de rango.
 * Guardar deja el resultado en BORRADOR: se valida y publica solo desde «Por validar».
 */
@Component({
  imports: [CampoDirective, FormsModule, RouterLink, MatIconModule, MatProgressBarModule],
  template: `
    @if (!examen()) { <mat-progress-bar mode="indeterminate" aria-label="Cargando examen" /> }
    @if (examen(); as ex) {
    <article class="captura">
      <button type="button" class="volver" (click)="volver()"><mat-icon aria-hidden="true">arrow_back</mat-icon>{{ resultado() ? 'Volver a la revisión' : 'Volver a la lista de trabajo' }}</button>

      <header class="cabecera">
        <span class="icono" aria-hidden="true"><mat-icon>{{ correccion() === '1' ? 'edit_note' : 'biotech' }}</mat-icon></span>
        <div class="titulos">
          <p class="ceja">{{ correccion() === '1' ? 'CORRECCIÓN DE RESULTADO' : resultado() ? 'EDICIÓN DEL BORRADOR' : 'INGRESO DE RESULTADOS' }}{{ ex.categoria ? ' · ' + ex.categoria.toUpperCase() : '' }}</p>
          <h1>{{ ex.nombre }}</h1>
          <p class="meta">
            @if (ex.codigo) { <span class="chip">{{ ex.codigo }}</span> }
            @if (ctx()?.solicitud) { <span>Solicitud <strong>{{ ctx()!.solicitud }}</strong></span> }
            @if (ctx()?.codigo_muestra) { <span class="punto">·</span><span>Muestra <strong>{{ ctx()!.codigo_muestra }}</strong></span> }
            @if (ex.tipo_muestra) { <span class="punto">·</span><span>{{ ex.tipo_muestra }}</span> }
          </p>
        </div>
      </header>

      @if (correccion() === '1') {
        <div class="aviso ambar" role="note"><mat-icon aria-hidden="true">history</mat-icon>
          <div><strong>Corrección de un resultado publicado</strong><span>Se creará una nueva versión que deberá validarse otra vez. La versión anterior se conserva en el historial.</span></div></div>
      }

      <div class="cuerpo">
        <div class="principal">
          <section class="panel" aria-labelledby="titulo-valores">
            <div class="panel-titulo">
              <div><h2 id="titulo-valores">Valores del examen</h2><p>Escribe el resultado de cada parámetro. Los decimales se separan con punto.</p></div>
              <span class="pastilla" [class.completa]="completos() === ex.parametros.length">{{ completos() }} de {{ ex.parametros.length }} completos</span>
            </div>
            <ul class="parametros">
              @for (p of ex.parametros; track p.id) {
                <li class="parametro" [class]="'parametro ' + nivel(p)">
                  <div class="p-nombre"><strong>{{ p.nombre }}</strong><small>Referencia: {{ referencia(p) }}{{ p.unidad ? ' ' + p.unidad : '' }}</small></div>
                  <label class="p-entrada" [attr.aria-label]="p.nombre">
                    <span class="caja"><input [appCampo]="numerico(p) ? 'decimal' : 'texto'" [campoMax]="numerico(p) ? 14 : 200" [campoMinimo]="-99999999"
                      [campoMaximo]="99999999" [campoRequerido]="true" [attr.inputmode]="numerico(p) ? 'decimal' : 'text'" [name]="'p' + p.id"
                      [(ngModel)]="valores[p.id]" type="text" autocomplete="off" [placeholder]="numerico(p) ? '0.0' : 'Resultado'" [disabled]="enviando()">
                      @if (p.unidad) { <span class="unidad">{{ p.unidad }}</span> }</span>
                  </label>
                  <div class="p-estado">
                    @switch (nivel(p)) {
                      @case ('normal') { <span class="nivel normal"><mat-icon aria-hidden="true">check</mat-icon>Normal</span> }
                      @case ('alto') { <span class="nivel alto"><mat-icon aria-hidden="true">arrow_upward</mat-icon>Alto</span> }
                      @case ('bajo') { <span class="nivel bajo"><mat-icon aria-hidden="true">arrow_downward</mat-icon>Bajo</span> }
                      @case ('anormal') { <span class="nivel alto"><mat-icon aria-hidden="true">priority_high</mat-icon>Anormal</span> }
                      @default { <span class="nivel vacio">Pendiente</span> }
                    }
                  </div>
                  @if (posicion(p); as pos) {
                    <div class="barra" aria-hidden="true"><span class="franja"></span>
                      @if (pos >= 0) { <span class="marca" [class]="'marca ' + nivel(p)" [style.left.%]="pos"></span> }
                      <span class="limite izq">{{ num(p.valor_min) }}</span><span class="limite der">{{ num(p.valor_max) }}</span></div>
                  }
                </li>
              }
            </ul>
          </section>

          <section class="panel" aria-labelledby="titulo-conclusion">
            <div class="panel-titulo"><div><h2 id="titulo-conclusion">Conclusión o comentario</h2><p>Opcional. Interpretación técnica del laboratorio que acompañará al resultado.</p></div></div>
            <label class="conclusion" aria-labelledby="titulo-conclusion">
              <textarea appCampo="texto" [campoMax]="1000" [campoMultilinea]="true" rows="4" name="conclusion" [(ngModel)]="conclusion"
                placeholder="Ej.: Valores dentro de los rangos de referencia." [disabled]="enviando()"></textarea>
              <span class="contador" [class.limite-cerca]="conclusion.length > 900">{{ conclusion.length }}/1000</span>
            </label>
          </section>
        </div>

        <aside class="lateral" aria-label="Paciente y resumen">
          @if (ctx()?.paciente) {
            <section class="panel tarjeta">
              <h2>Paciente</h2>
              <div class="persona"><span class="avatar" aria-hidden="true">{{ iniciales(ctx()!.paciente) }}</span>
                <div><strong>{{ ctx()!.paciente }}</strong><small>CI {{ ctx()!.cedula }}</small></div></div>
              @if (ctx()?.solicitud_id) { <a class="enlace" [routerLink]="['/solicitudes', ctx()!.solicitud_id]">Ver solicitud {{ ctx()!.solicitud }}</a> }
            </section>
          }
          <section class="panel tarjeta">
            <h2>Resumen</h2>
            <div class="progreso" role="progressbar" [attr.aria-valuenow]="completos()" aria-valuemin="0" [attr.aria-valuemax]="ex.parametros.length">
              <span [style.width.%]="ex.parametros.length ? completos() * 100 / ex.parametros.length : 0"></span></div>
            <dl class="datos">
              <div><dt>Parámetros completos</dt><dd>{{ completos() }} / {{ ex.parametros.length }}</dd></div>
              <div><dt>Fuera de rango</dt><dd [class.rojo]="fueraDeRango() > 0">{{ fueraDeRango() }}</dd></div>
              @if (ex.requiere_ayuno) { <div><dt>Requería ayuno</dt><dd>Sí</dd></div> }
            </dl>
          </section>
          <section class="nota"><mat-icon aria-hidden="true">info</mat-icon>
            <p>Al guardar, el resultado pasa a <strong>Por validar</strong>. El paciente lo verá solo cuando se valide y publique.</p></section>
        </aside>
      </div>

      <footer class="acciones" aria-label="Acciones">
        @if (error()) { <p class="error" role="alert"><mat-icon aria-hidden="true">error_outline</mat-icon>{{ error() }}</p> }
        <span class="espacio"></span>
        <button type="button" class="boton secundario" [disabled]="enviando()" (click)="volver()">Cancelar</button>
        <button type="button" class="boton primario" [disabled]="enviando()" (click)="guardar()"><mat-icon aria-hidden="true">send</mat-icon>{{ enviando() ? 'Guardando…' : 'Guardar y enviar a validación' }}</button>
      </footer>
    </article>
    }`,
  styleUrl: './resultado-form.scss',
})
export class ResultadoForm {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  // parámetros de ruta y query (withComponentInputBinding)
  readonly detalle = input.required<string>();
  readonly tipo = input<string>();
  readonly resultado = input<string>();
  readonly correccion = input<string>();

  private api = inject(ApiService);
  private router = inject(Router);
  private location = inject(Location);
  protected examen = signal<Json | null>(null);
  /** Paciente y solicitud: llegan desde la lista de trabajo o se leen del resultado al editar. */
  protected ctx = signal<Json | null>((history.state?.contexto as Json) ?? null);
  protected valores: Record<number, any> = {};
  protected conclusion = '';
  protected enviando = signal(false);
  protected error = signal('');
  protected num = num;
  // Se recalcula en cada detección de cambios (los valores son un objeto simple enlazado con ngModel).
  protected completos = () => (this.examen()?.['parametros'] ?? []).filter((p: Json) => this.lleno(p)).length;
  protected fueraDeRango = () => (this.examen()?.['parametros'] ?? []).filter((p: Json) => ['alto', 'bajo', 'anormal'].includes(this.nivel(p))).length;

  async ngOnInit() {
    try {
      const ex = await this.api.get(`/api/publico/examenes/${this.tipo()}`);
      if (this.resultado()) {
        const r = await this.api.get(`/api/resultados/${this.resultado()}`);
        this.conclusion = r['conclusion'] ?? '';
        for (const v of r['valores']) this.valores[v.parametro_id] = v.valor_numerico ?? v.valor_texto;
        this.ctx.set({ paciente: r['paciente'], cedula: r['cedula'], solicitud: r['solicitud_codigo'],
          solicitud_id: r['solicitud_id'], codigo_muestra: r['codigo_muestra'] });
      }
      this.examen.set(ex);
    } catch (e) { this.api.fallo(e); }
  }

  protected numerico(p: Json) { return p['valor_min'] !== null || p['valor_max'] !== null; }
  private lleno(p: Json): boolean { const v = this.valores[p['id']]; return v !== undefined && v !== null && String(v).trim() !== ''; }

  protected referencia(p: Json): string {
    if (p['valor_min'] !== null && p['valor_max'] !== null) return num(p['valor_min']) + ' – ' + num(p['valor_max']);
    if (p['valor_min'] !== null) return '≥ ' + num(p['valor_min']);
    if (p['valor_max'] !== null) return '≤ ' + num(p['valor_max']);
    return p['referencia_texto'] ?? '—';
  }

  protected nivel(p: Json): Nivel {
    if (!this.lleno(p)) return 'vacio';
    const v = this.valores[p['id']];
    if (this.numerico(p)) {
      const n = Number(v);
      if (!Number.isFinite(n)) return 'vacio';
      if (p['valor_min'] !== null && n < p['valor_min']) return 'bajo';
      if (p['valor_max'] !== null && n > p['valor_max']) return 'alto';
      return 'normal';
    }
    if (p['referencia_texto'] === 'Informativo') return 'normal';
    return String(v).trim().toLowerCase() === String(p['referencia_texto']).toLowerCase() ? 'normal' : 'anormal';
  }

  /** null: sin barra (sin límites); -1: barra sin marca (aún sin valor); 2–98: posición del valor. */
  protected posicion(p: Json): number | null {
    const a = p['valor_min'], b = p['valor_max'];
    if (a === null || b === null || Number(b) <= Number(a)) return null;
    const n = Number(this.valores[p['id']]);
    if (!this.lleno(p) || !Number.isFinite(n)) return -1;
    return Math.min(98, Math.max(2, 25 + ((n - Number(a)) / (Number(b) - Number(a))) * 50));
  }

  protected iniciales(nombre: unknown): string {
    return String(nombre || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase() || '?';
  }

  protected volver(): void {
    if (this.enviando()) return;
    if (this.resultado()) void this.router.navigate(['/resultados', this.resultado()]);
    else if (history.length > 1) this.location.back();
    else void this.router.navigate(['/laboratorio']);
  }

  /** Captura del resultado: queda en BORRADOR. La validación y publicación se hacen solo desde «Por validar». */
  async guardar() {
    if (this.enviando() || !this.examen() || !validarCampos(this.campos)) return;
    const cantidad = this.examen()!['parametros']?.length ?? 0;
    if (cantidad < 1 || cantidad > 100) return this.error.set('El examen debe tener entre 1 y 100 parámetros.');
    const ex = this.examen()!;
    const faltan = ex['parametros'].filter((p: Json) => !this.lleno(p));
    if (faltan.length) return this.error.set(`Completa: ${faltan.map((p: Json) => p['nombre']).join(', ')}`);
    this.error.set('');
    this.enviando.set(true);
    let id: number | null = null;
    const ok = await this.api.ejecutar(async () => {
      const r = await this.api.post('/api/resultados', {
        detalle_id: Number(this.detalle()),
        valores: ex['parametros'].map((p: Json) => this.numerico(p)
          ? { parametro_id: p['id'], valor_numerico: Number(this.valores[p['id']]) }
          : { parametro_id: p['id'], valor_texto: String(this.valores[p['id']]).trim() }),
        ...(this.conclusion.trim() ? { conclusion: this.conclusion.trim() } : {}),
        es_correccion: this.correccion() === '1',
      });
      id = r['resultado_id'];
    }, 'Resultado enviado a validación');
    this.enviando.set(false);
    if (!ok || !id) return;
    // Captura nueva: volver a la lista para seguir con el siguiente examen.
    // Edición o corrección (llega desde la revisión): volver a la pantalla de revisión.
    if (this.resultado()) await this.router.navigate(['/resultados', id]);
    else await this.router.navigate(['/laboratorio']);
  }
}
