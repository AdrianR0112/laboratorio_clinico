import { Component, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { RouterLink } from '@angular/router';
import { MatIconModule } from '@angular/material/icon';
import { Json } from '../core/api.service';
import { ConsultaAuto, todas } from '../shared/consulta-auto';
import { EstadoComponent } from '../shared/componentes';
import { LabAvisos, LabVacio, LabPaginacion } from '../shared/lab-ui';
import { iniciales, leerResultados, limitarPagina } from '../shared/medico-datos';
import { fecha, fechaHora } from '../shared/formato';

@Component({
  imports: [RouterLink, MatIconModule, EstadoComponent, LabAvisos, LabVacio, LabPaginacion],
  templateUrl: './medico-resultados.html',
  styleUrls: ['./laboratorio.scss', './medico.scss'],
})
export class ResultadosMedico {
  private http = inject(HttpClient);
  protected soloAlterados = signal(true);
  private paginaElegida = signal(1);
  protected auto = new ConsultaAuto<Json[], boolean>([], true, q => leerResultados(this.http, q),
    xs => this.paginaElegida.update(n => limitarPagina(n, xs.length)));
  protected pagina = computed(() => limitarPagina(this.paginaElegida(), this.auto.datos().length));
  protected visibles = computed(() => this.auto.datos().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected pacientes = computed(() => new Set(this.auto.datos().map(r => r['paciente_id'])).size);
  protected corregidos = computed(() => this.auto.datos().filter(r => r['estado'] === 'CORREGIDO').length);
  protected fh = fechaHora;
  protected iniciales = iniciales;

  protected filtrar(alterados: boolean): void {
    if (alterados === this.soloAlterados()) return;
    this.soloAlterados.set(alterados);
    this.paginaElegida.set(1);
    this.auto.cambiar(alterados);
  }
  protected irPagina(n: number): void {
    this.paginaElegida.set(limitarPagina(n, this.auto.datos().length));
  }
}

@Component({
  imports: [RouterLink, MatIconModule, EstadoComponent, LabAvisos, LabVacio, LabPaginacion],
  templateUrl: './medico-tratamientos.html',
  styleUrls: ['./laboratorio.scss', './medico.scss'],
})
export class TratamientosMedico {
  private http = inject(HttpClient);
  protected estado = signal('');
  protected readonly filtros = [
    { valor: '', titulo: 'Todos' }, { valor: 'ACTIVO', titulo: 'Activos' },
    { valor: 'FINALIZADO', titulo: 'Finalizados' }, { valor: 'SUSPENDIDO', titulo: 'Suspendidos' },
  ];
  private paginaElegida = signal(1);
  protected auto = new ConsultaAuto<Json[], string>([], '',
    estado => todas(this.http, '/api/tratamientos', { estado }, 'tratamiento_id'),
    xs => this.paginaElegida.update(n => limitarPagina(n, xs.length)));
  protected pagina = computed(() => limitarPagina(this.paginaElegida(), this.auto.datos().length));
  protected visibles = computed(() => this.auto.datos().slice((this.pagina() - 1) * 25, this.pagina() * 25));
  protected pacientes = computed(() => new Set(this.auto.datos().map(t => t['paciente_id'])).size);
  protected indicaciones = computed(() => this.auto.datos().reduce((n, t) => n + Number(t['total_indicaciones'] || 0), 0));
  protected f = fecha;
  protected iniciales = iniciales;
  protected evolucion(valor: unknown): string {
    if (!valor) return 'Sin seguimiento';
    const texto = String(valor).replaceAll('_', ' ').toLocaleLowerCase('es');
    return texto.charAt(0).toLocaleUpperCase('es') + texto.slice(1);
  }
  protected filtrar(estado: string): void {
    if (estado === this.estado() || !this.filtros.some(f => f.valor === estado)) return;
    this.estado.set(estado);
    this.paginaElegida.set(1);
    this.auto.cambiar(estado);
  }
  protected irPagina(n: number): void {
    this.paginaElegida.set(limitarPagina(n, this.auto.datos().length));
  }
}

