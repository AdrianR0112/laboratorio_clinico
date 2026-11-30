import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { Component, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { ApiService, Json } from '../core/api.service';
import { num } from '../shared/formato';

/** Formulario de resultados generado a partir de los parámetros del examen (marca valores fuera de rango). */
@Component({
  imports: [CampoDirective, FormsModule, MatCardModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatIconModule, MatProgressBarModule],
  template: `
    <h2>{{ correccion() === '1' ? 'Corregir resultado' : 'Registrar resultado' }}</h2>
    @if (!examen()) { <mat-progress-bar mode="indeterminate" /> }
    @if (examen(); as ex) {
      @if (correccion() === '1') {
        <mat-card class="aviso"><mat-card-content>Corrección de un resultado publicado: se creará una nueva versión
          que deberá validarse nuevamente.</mat-card-content></mat-card>
      }
      <mat-card><mat-card-content>
        <h3>{{ ex.nombre }}</h3>
        @for (p of ex.parametros; track p.id) {
          <mat-form-field class="full" [class.fuera]="fuera(p)">
            <mat-label>{{ p.nombre }}{{ p.unidad ? ' (' + p.unidad + ')' : '' }}</mat-label>
            <input [appCampo]="numerico(p) ? 'decimal' : 'texto'" [campoMax]="numerico(p) ? 14 : 200" [campoMinimo]="-99999999" [campoMaximo]="99999999" [campoRequerido]="true" [attr.inputmode]="numerico(p) ? 'decimal' : 'text'" matInput [(ngModel)]="valores[p.id]" type="text">
            @if (fuera(p)) { <mat-icon matSuffix class="alerta">warning</mat-icon> }
            <mat-hint>Referencia: {{ numerico(p) ? num(p.valor_min) + ' – ' + num(p.valor_max) : p.referencia_texto }}</mat-hint>
          </mat-form-field>
        }
        <mat-form-field class="full"><mat-label>Conclusión / comentario</mat-label>
          <textarea appCampo="texto" [campoMax]="1000"  [campoMultilinea]="true" matInput rows="3" [(ngModel)]="conclusion"></textarea></mat-form-field>
        @if (error()) { <p class="error">{{ error() }}</p> }
        <div class="acciones">
          <button mat-stroked-button [disabled]="enviando()" (click)="guardar(false)"><mat-icon>save</mat-icon>Guardar borrador</button>
          <button mat-flat-button [disabled]="enviando()" (click)="guardar(true)"><mat-icon>verified</mat-icon>Guardar, validar y publicar</button>
        </div>
      </mat-card-content></mat-card>
    }`,
  styles: `.full { width: 100%; margin-bottom: 4px; } .aviso { background: #fff3cd; margin-bottom: 12px; }
           .alerta, .fuera .mat-mdc-form-field-hint { color: var(--mat-sys-error); } .error { color: var(--mat-sys-error); }`,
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
  protected examen = signal<Json | null>(null);
  protected valores: Record<number, any> = {};
  protected conclusion = '';
  protected enviando = signal(false);
  protected error = signal('');
  protected num = num;

  async ngOnInit() {
    try {
      const ex = await this.api.get(`/api/publico/examenes/${this.tipo()}`);
      if (this.resultado()) {
        const r = await this.api.get(`/api/resultados/${this.resultado()}`);
        this.conclusion = r['conclusion'] ?? '';
        for (const v of r['valores']) this.valores[v.parametro_id] = v.valor_numerico ?? v.valor_texto;
      }
      this.examen.set(ex);
    } catch (e) { this.api.fallo(e); }
  }

  protected numerico(p: Json) { return p['valor_min'] !== null || p['valor_max'] !== null; }

  protected fuera(p: Json): boolean {
    const v = this.valores[p['id']];
    if (v === undefined || v === null || v === '') return false;
    if (this.numerico(p)) {
      const n = Number(v);
      return (p['valor_min'] !== null && n < p['valor_min']) || (p['valor_max'] !== null && n > p['valor_max']);
    }
    return p['referencia_texto'] !== 'Informativo' && String(v).trim().toLowerCase() !== String(p['referencia_texto']).toLowerCase();
  }

  async guardar(publicar: boolean) {
    if (this.enviando() || !this.examen() || !validarCampos(this.campos)) return;
    const cantidad = this.examen()!["parametros"]?.length ?? 0;
    if (cantidad < 1 || cantidad > 100) return this.error.set("El examen debe tener entre 1 y 100 parámetros.");
    const ex = this.examen()!;
    const faltan = ex['parametros'].filter((p: Json) => this.valores[p['id']] === undefined || this.valores[p['id']] === '' || this.valores[p['id']] === null);
    if (faltan.length) return this.error.set(`Complete: ${faltan.map((p: Json) => p['nombre']).join(', ')}`);
    this.error.set('');
    this.enviando.set(true);
    let id: number | null = null;
    const ok = await this.api.ejecutar(async () => {
      const r = await this.api.postEtag('/api/resultados', {
        detalle_id: Number(this.detalle()),
        valores: ex['parametros'].map((p: Json) => this.numerico(p)
          ? { parametro_id: p['id'], valor_numerico: Number(this.valores[p['id']]) }
          : { parametro_id: p['id'], valor_texto: String(this.valores[p['id']]).trim() }),
        ...(this.conclusion.trim() ? { conclusion: this.conclusion.trim() } : {}),
        es_correccion: this.correccion() === '1',
      });
      id = r.datos['resultado_id'];
      if (publicar) await this.api.post(`/api/resultados/${id}/validar`, {}, { ifMatch: r.etag });
    }, publicar ? 'Resultado validado y publicado' : 'Borrador guardado');
    this.enviando.set(false);
    if (ok && id) await this.router.navigate(['/resultados', id]);
  }
}
