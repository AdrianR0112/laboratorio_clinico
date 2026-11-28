import { Component, input } from '@angular/core';
import { MatIconModule } from '@angular/material/icon';
import { claseEstado, num } from './formato';

/** Chip de estado con color según el valor. */
@Component({
  selector: 'app-estado',
  template: `<span [class]="clase()">{{ (valor() ?? '—').replaceAll('_', ' ') }}</span>`,
})
export class EstadoComponent {
  readonly valor = input<string | null | undefined>();
  protected clase = () => claseEstado(this.valor());
}

/** Tabla de valores de un resultado con resaltado de los fuera de rango. */
@Component({
  selector: 'app-tabla-valores',
  imports: [MatIconModule],
  template: `
    <table class="tabla">
      <thead><tr><th>Parámetro</th><th>Resultado</th><th>Unidad</th><th>Referencia</th></tr></thead>
      <tbody>
        @for (v of valores(); track v.parametro_id ?? v.parametro) {
          <tr [class.fuera]="v.fuera_rango">
            <td>{{ v.parametro }}</td>
            <td class="valor">
              {{ v.valor_numerico !== null && v.valor_numerico !== undefined ? num(v.valor_numerico) : (v.valor_texto ?? '—') }}
              @if (v.fuera_rango) { <mat-icon inline>warning</mat-icon> }
            </td>
            <td>{{ v.unidad ?? '' }}</td>
            <td>{{ v.valor_min !== null || v.valor_max !== null ? num(v.valor_min) + ' – ' + num(v.valor_max) : (v.referencia_texto ?? '—') }}</td>
          </tr>
        }
      </tbody>
    </table>`,
  styles: `.fuera .valor { color: var(--mat-sys-error); font-weight: 600; }`,
})
export class TablaValoresComponent {
  readonly valores = input<any[]>([]);
  protected num = num;
}

/** Fila etiqueta/valor. */
@Component({
  selector: 'app-dato',
  template: `<div class="dato"><span class="etq">{{ etiqueta() }}</span><span>{{ valor() }}</span></div>`,
  styles: `.dato { display: flex; gap: 12px; padding: 3px 0; } .etq { width: 170px; flex: none; color: var(--mat-sys-on-surface-variant); }`,
})
export class DatoComponent {
  readonly etiqueta = input('');
  readonly valor = input<string | number | null | undefined>('');
}
