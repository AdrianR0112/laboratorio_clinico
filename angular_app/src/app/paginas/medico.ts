import { Component, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { MatIconModule } from '@angular/material/icon';
import { Json } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { CampoDirective } from '../shared/campo.directive';
import { ConsultaAuto, todas } from '../shared/consulta-auto';
import { EstadoComponent } from '../shared/componentes';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { PERIODOS, busquedaValida, coincide, enPeriodo, iniciales, leerResultados, limitarPagina } from '../shared/medico-datos';
import { fecha, fechaHora } from '../shared/formato';

const UI = [RouterLink, FormsModule, CampoDirective, MatIconModule, EstadoComponent, LabAvisos, LabVacio, LabPaginacion];

/** Valor de una lista solo si está permitido; si no, sin filtro. */
function permitido(valor: string, opciones: readonly string[]): string {
  return opciones.includes(valor) ? valor : '';
}

// ------------------------------------------------------------------ resultados
@Component({
  imports: UI,
  templateUrl: './medico-resultados.html',
  styleUrls: ['./laboratorio.scss', './medico.scss'],
})
export class ResultadosMedico {
  private http = inject(HttpClient);
  private paginaElegida = signal(1);
  // La API devuelve todos los resultados publicados; los filtros se aplican al instante en el navegador.
  protected auto = new ConsultaAuto<Json[], boolean>([], true, () => leerResultados(this.http),
    () => this.paginaElegida.update(n => limitarPagina(n, this.filtrados().length)));

  protected readonly periodos = PERIODOS;
  protected busqueda = signal('');
  protected area = signal('');
  protected estado = signal('');
  protected periodo = signal('');
  protected areas = computed(() => [...new Set(this.auto.datos().map(r => r['categoria']).filter(Boolean))].sort());
  protected filtrados = computed(() => {
    const texto = this.busqueda(), area = this.area(), estado = this.estado(), periodo = this.periodo();
    return this.auto.datos().filter(r =>
      (!area || r['categoria'] === area) && (!estado || r['estado'] === estado) &&
      enPeriodo(r['fecha_validacion'] || r['fecha_resultado'], periodo) &&
      coincide(texto, [r['paciente'], r['cedula'], r['examen'], r['solicitud_codigo'], r['medico_solicitante']]));
  });
  protected filtrando = computed(() => !!(this.busqueda().trim() || this.area() || this.estado() || this.periodo()));
  protected pagina = computed(() => limitarPagina(this.paginaElegida(), this.filtrados().length));
  protected visibles = computed(() => this.filtrados().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected pacientes = computed(() => new Set(this.filtrados().map(r => r['paciente_id'])).size);
  protected corregidos = computed(() => this.filtrados().filter(r => r['estado'] === 'CORREGIDO').length);
  protected fh = fechaHora;
  protected iniciales = iniciales;

  protected buscar(v: string): void { if (busquedaValida(v)) { this.busqueda.set(v); this.paginaElegida.set(1); } }
  protected elegirArea(v: string): void { this.area.set(permitido(v, this.areas())); this.paginaElegida.set(1); }
  protected elegirEstado(v: string): void { this.estado.set(permitido(v, ['PUBLICADO', 'CORREGIDO'])); this.paginaElegida.set(1); }
  protected elegirPeriodo(v: string): void { this.periodo.set(permitido(v, PERIODOS.map(p => p.valor))); this.paginaElegida.set(1); }
  protected limpiar(): void {
    this.busqueda.set(''); this.area.set(''); this.estado.set(''); this.periodo.set(''); this.paginaElegida.set(1);
  }
  protected irPagina(n: number): void { this.paginaElegida.set(limitarPagina(n, this.filtrados().length)); }
}

// ------------------------------------------------------------------ tratamientos
@Component({
  imports: UI,
  templateUrl: './medico-tratamientos.html',
  styleUrls: ['./laboratorio.scss', './medico.scss'],
})
export class TratamientosMedico {
  private http = inject(HttpClient);
  private auth = inject(AuthService);
  private paginaElegida = signal(1);
  protected auto = new ConsultaAuto<Json[], string>([], '',
    () => todas(this.http, '/api/tratamientos', {}, 'tratamiento_id'),
    () => this.paginaElegida.update(n => limitarPagina(n, this.filtrados().length)));

  protected readonly estados = [
    { valor: '', titulo: 'Todos' }, { valor: 'ACTIVO', titulo: 'Activos' },
    { valor: 'FINALIZADO', titulo: 'Finalizados' }, { valor: 'SUSPENDIDO', titulo: 'Suspendidos' },
  ];
  protected readonly evoluciones = [
    { valor: '', texto: 'Cualquier evolución' }, { valor: 'SIN', texto: 'Sin seguimiento' },
    { valor: 'MEJORA', texto: 'Mejora' }, { valor: 'ESTABLE', texto: 'Estable' },
    { valor: 'EMPEORA', texto: 'Empeora' }, { valor: 'ALTA', texto: 'Alta' },
  ];
  protected busqueda = signal('');
  protected estado = signal('');
  protected autoria = signal('');      // '' todos · 'MIOS' solo los que indicó el médico de la sesión
  protected evolucionFiltro = signal('');
  private miMedicoId = computed(() => this.auth.usuario()?.medico_id ?? null);

  /** Todos los filtros excepto el estado: así los botones de estado muestran cuántos hay de cada uno. */
  private base = computed(() => {
    const texto = this.busqueda(), autoria = this.autoria(), ev = this.evolucionFiltro(), yo = this.miMedicoId();
    return this.auto.datos().filter(t =>
      (autoria !== 'MIOS' || t['medico_id'] === yo) &&
      (!ev || (ev === 'SIN' ? !t['ultima_evolucion'] : t['ultima_evolucion'] === ev)) &&
      coincide(texto, [t['paciente'], t['cedula'], t['diagnostico'], t['cie10'], t['medico']]));
  });
  protected filtrados = computed(() => this.base().filter(t => !this.estado() || t['estado'] === this.estado()));
  protected cuantos(estado: string): number { return estado ? this.base().filter(t => t['estado'] === estado).length : this.base().length; }
  protected filtrando = computed(() => !!(this.busqueda().trim() || this.estado() || this.autoria() || this.evolucionFiltro()));
  protected pagina = computed(() => limitarPagina(this.paginaElegida(), this.filtrados().length));
  protected visibles = computed(() => this.filtrados().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected pacientes = computed(() => new Set(this.filtrados().map(t => t['paciente_id'])).size);
  protected indicaciones = computed(() => this.filtrados().reduce((n, t) => n + Number(t['total_indicaciones'] || 0), 0));
  protected f = fecha;
  protected iniciales = iniciales;
  protected esMio(t: Json): boolean { return t['medico_id'] === this.miMedicoId(); }

  protected evolucion(valor: unknown): string {
    if (!valor) return 'Sin seguimiento';
    const texto = String(valor).replaceAll('_', ' ').toLocaleLowerCase('es');
    return texto.charAt(0).toLocaleUpperCase('es') + texto.slice(1);
  }
  protected buscar(v: string): void { if (busquedaValida(v)) { this.busqueda.set(v); this.paginaElegida.set(1); } }
  protected filtrar(estado: string): void {
    if (!this.estados.some(e => e.valor === estado)) return;
    this.estado.set(estado); this.paginaElegida.set(1);
  }
  protected elegirAutoria(v: string): void { this.autoria.set(permitido(v, ['MIOS'])); this.paginaElegida.set(1); }
  protected elegirEvolucion(v: string): void { this.evolucionFiltro.set(permitido(v, this.evoluciones.map(e => e.valor))); this.paginaElegida.set(1); }
  protected limpiar(): void {
    this.busqueda.set(''); this.estado.set(''); this.autoria.set(''); this.evolucionFiltro.set(''); this.paginaElegida.set(1);
  }
  protected irPagina(n: number): void { this.paginaElegida.set(limitarPagina(n, this.filtrados().length)); }
}
