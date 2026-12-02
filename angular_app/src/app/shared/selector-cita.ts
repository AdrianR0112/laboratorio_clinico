import { Component, inject, input, model, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService, Json } from '../core/api.service';
import { fecha, hora } from './formato';

@Component({
  selector: 'app-selector-cita',
  imports: [FormsModule],
  template: `
    <label class="campo-cita">
      <span>Cita vinculada (opcional)</span>
      <select [ngModel]="citaId()" (ngModelChange)="citaId.set($event)" [disabled]="cargando() || bloqueado()">
        <option [ngValue]="null">Sin vínculo con una cita</option>
        @if (actual(); as c) {
          <option [ngValue]="c.cita_id">{{ etiqueta(c) }} · vínculo actual</option>
        }
        @for (c of citas(); track c.cita_id) {
          @if (c.cita_id !== actual()?.['cita_id']) { <option [ngValue]="c.cita_id">{{ etiqueta(c) }}</option> }
        }
      </select>
    </label>
    <p class="ayuda">La cita es gratuita. El pago corresponde únicamente a los exámenes de la solicitud.</p>
    @if (cargando()) { <p role="status">Cargando citas disponibles…</p> }
    @else if (error()) {
      <p role="alert">{{ error() }} <button type="button" (click)="cargar()" [disabled]="bloqueado()">Reintentar</button></p>
    } @else if (!citas().length) { <p class="ayuda">No hay otras citas activas disponibles para vincular.</p> }
  `,
  styles: `:host { display: block; margin: 12px 0 20px; }
    .campo-cita { display: grid; gap: 8px; font-weight: 600; }
    select { width: 100%; padding: 12px; border: 1px solid #aab7c4; border-radius: 8px; background: white; color: #243746; font: inherit; }
    .ayuda { font-size: 13px; line-height: 1.5; color: #536574; margin: 8px 0; }`,
})
export class SelectorCita {
  readonly pacienteId = input.required<number>();
  readonly actual = input<Json | null>(null);
  readonly bloqueado = input(false);
  readonly citaId = model<number | null>(null);
  private api = inject(ApiService);
  protected citas = signal<Json[]>([]);
  protected cargando = signal(true);
  protected error = signal('');

  ngOnInit() { void this.cargar(); }
  protected etiqueta(c: Json): string {
    return `${c['codigo']} · ${fecha(c['fecha'])} ${hora(c['hora_inicio'])}${c['motivo'] ? ' · ' + c['motivo'] : ''}`;
  }
  protected async cargar() {
    this.cargando.set(true); this.error.set('');
    try { this.citas.set(await this.api.get<Json[]>('/api/citas/vinculables', { paciente_id: this.pacienteId() })); }
    catch { this.error.set('No se pudieron cargar las citas. Puedes continuar sin añadir un vínculo.'); }
    finally { this.cargando.set(false); }
  }
}
