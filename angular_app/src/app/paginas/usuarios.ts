import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { Component, DestroyRef, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialog, MatDialogRef } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { HttpClient } from '@angular/common/http';
import { ConsultaAuto, todas } from '../shared/consulta-auto';
import { LabAvisos } from '../shared/lab-ui';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json } from '../core/api.service';
import { DialogoUsuario } from './dialogo-usuario';
import { AuthService } from '../core/auth.service';
import { fechaHora } from '../shared/formato';

export const ROLES = ['PACIENTE', 'LABORATORISTA', 'MEDICO', 'ADMIN'] as const;

const ETIQUETAS: Record<string, string> = {
  ADMIN: 'Administrador',
  MEDICO: 'Médico',
  LABORATORISTA: 'Laboratorista',
  PACIENTE: 'Paciente',
};

export function etiquetaRol(codigo: string): string {
  return ETIQUETAS[codigo] ?? codigo;
}

export function rolesDe(usuario: Json): string[] {
  return String(usuario['roles'] ?? '')
    .split(',')
    .map((rol) => rol.trim())
    .filter(Boolean);
}

export function inicialesDe(nombre: string): string {
  const partes = (nombre || '').trim().split(/\s+/).filter(Boolean);
  if (!partes.length) return '?';
  const ultima = partes.length > 1 ? partes[partes.length - 1] : '';
  return (partes[0][0] + (ultima[0] ?? '')).toUpperCase();
}

interface PersonalForm {
  rol: string;
  nombres: string;
  apellidos: string;
  cedula: string;
  telefono: string;
  email: string;
  password: string;
  especialidad_id: number | null;
  registro_profesional: string;
  area: string;
}

@Component({
  selector: 'app-dialogo-personal',
  imports: [CampoDirective, FormsModule, MatIconModule],
  templateUrl: './dialogo-personal.html',
  styleUrl: './dialogo-personal.scss',
})
export class DialogoPersonal {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  protected datos = inject<{ especialidades: Json[] }>(MAT_DIALOG_DATA);
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoPersonal>);
  protected enviando = signal(false);
  protected verClave = signal(false);
  protected errores = signal<Record<string, string>>({});
  protected f: PersonalForm = {
    rol: 'MEDICO',
    nombres: '',
    apellidos: '',
    cedula: '',
    telefono: '',
    email: '',
    password: '',
    especialidad_id: null,
    registro_profesional: '',
    area: '',
  };

  protected cerrar() {
    if (!this.enviando()) this.ref.close();
  }

  protected limpiar(campo: string) {
    if (!this.errores()[campo]) return;
    const siguiente = { ...this.errores() };
    delete siguiente[campo];
    this.errores.set(siguiente);
  }

  protected async crear() {
    if (this.enviando() || !validarCampos(this.campos) || !this.valido()) return;
    this.enviando.set(true);
    this.ref.disableClose = true;
    const cuerpo: Json = {};
    for (const [clave, valor] of Object.entries(this.f)) {
      if (valor !== '' && valor !== null) cuerpo[clave] = valor;
    }
    // No enviar datos profesionales ocultos que pertenecen a otro rol.
    cuerpo['email'] = this.f.email.toLowerCase();
    cuerpo['nombres'] = this.f.nombres.trim();
    cuerpo['apellidos'] = this.f.apellidos.trim();
    if (this.f.rol !== 'MEDICO') delete cuerpo['especialidad_id'];
    if (this.f.rol !== 'LABORATORISTA') delete cuerpo['area'];
    if (this.f.rol === 'ADMIN') delete cuerpo['registro_profesional'];
    if (this.f.rol === 'ADMIN') {
      for (const campo of ['nombres','apellidos','cedula','telefono','area','especialidad_id','registro_profesional']) delete cuerpo[campo];
    }
    const ok = await this.api.ejecutar(() => this.api.post('/api/usuarios/personal', cuerpo), 'Personal creado');
    this.enviando.set(false);
    this.ref.disableClose = false;
    if (ok) this.ref.close(true);
  }

  private valido(): boolean {
    const f = this.f;
    const errores: Record<string, string> = {};
    if (!['ADMIN', 'MEDICO', 'LABORATORISTA'].includes(f.rol)) errores['rol'] = 'Elige un rol válido.';
    if (f.rol !== 'ADMIN' && !f.nombres.trim()) errores['nombres'] = 'Ingresa los nombres.';
    if (f.rol !== 'ADMIN' && !f.apellidos.trim()) errores['apellidos'] = 'Ingresa los apellidos.';
    if (f.rol !== 'ADMIN' && !/^\d{10}(\d{3})?$/.test(f.cedula.trim())) errores['cedula'] = 'Usa 10 dígitos, o 13 si es RUC.';
    if (f.rol !== 'ADMIN' && f.telefono.trim() && !/^0\d{8,9}$/.test(f.telefono.trim())) errores['telefono'] = 'Ejemplo: 0991234567.';
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(f.email.trim())) errores['email'] = 'Ingresa un correo válido.';
    if (!/^(?=.*[a-z])(?=.*[A-Z])(?=.*\d).{8,128}$/.test(f.password)) {
      errores['password'] = 'Mínimo 8 caracteres, con mayúscula, minúscula y número.';
    }
    if (f.rol === 'MEDICO' && !this.datos.especialidades.some(e => Number(e['id']) === Number(f.especialidad_id))) errores['especialidad_id'] = 'Elige una especialidad.';
    if (f.rol !== 'ADMIN' && f.registro_profesional.trim().length < 3) {
      errores['registro_profesional'] = 'Mínimo 3 caracteres.';
    }
    this.errores.set(errores);
    return Object.keys(errores).length === 0;
  }
}

@Component({
  selector: 'app-usuarios',
  imports: [CampoDirective, FormsModule, MatIconModule, LabAvisos],
  templateUrl: './usuarios.html',
  styleUrl: './usuarios.scss',
})
export class Usuarios {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private api = inject(ApiService);
  private auth = inject(AuthService);
  private http = inject(HttpClient);
  private dialog = inject(MatDialog);
  private destroyRef = inject(DestroyRef);
  protected roles = ROLES;
  protected buscar = '';
  protected rol = '';
  protected estadoFiltro = signal('todos');
  protected visibles = computed(() => this.items().filter(u => this.estadoFiltro() === 'todos' || !!u['activo'] === (this.estadoFiltro() === 'activos')));
  protected guardandoId = signal<number | null>(null);
  protected abriendo = signal(false);
  protected ocupado = computed(() => this.abriendo() || this.guardandoId() !== null);
  // Cada navegador consulta la API compartida; no depende de localStorage ni de otra pestaña.
  protected auto = new ConsultaAuto<Json[], Json>([], { buscar: '', rol: '' },
    q => todas(this.http, '/api/usuarios', q, 'usuario_id'), undefined, 5_000);
  protected items = this.auto.datos;
  protected total = computed(() => this.items().length);
  protected cargando = this.auto.inicial;
  protected fh = fechaHora;
  protected etiqueta = etiquetaRol;
  protected iniciales = inicialesDe;
  protected listaRoles = rolesDe;
  protected resumen = computed(() => {
    const lista = this.items();
    const cuenta = (codigo: string) => lista.filter(usuario => rolesDe(usuario).includes(codigo)).length;
    return {
      total: this.total(), medicos: cuenta('MEDICO'), laboratoristas: cuenta('LABORATORISTA'),
      administradores: cuenta('ADMIN'), activos: lista.filter(usuario => usuario['activo']).length,
    };
  });

  protected rolPrincipal(usuario: Json): string { return rolesDe(usuario)[0] ?? 'PACIENTE'; }
  protected disponibles(usuario: Json): readonly string[] {
    const asignados = new Set(rolesDe(usuario));
    return this.roles.filter(rol => !asignados.has(rol) && (rol === 'ADMIN' || usuario[rol === 'MEDICO' ? 'medico_id' : rol === 'LABORATORISTA' ? 'laboratorista_id' : 'paciente_id']));
  }

  cargar(): void {
    if (!validarCampos(this.campos) || (this.rol && !this.roles.includes(this.rol as typeof ROLES[number]))) return;
    // Guardar una copia de los filtros aplicados: escribir no modifica la consulta periódica.
    this.auto.cambiar({ buscar: this.buscar.trim(), rol: this.rol });
  }

  async nuevo(): Promise<void> {
    if (this.ocupado()) return;
    this.abriendo.set(true);
    const liberar = this.auto.pausar();
    try {
      const catalogo = await this.api.get('/api/usuarios/catalogos');
      if (this.destroyRef.destroyed) return;
      await firstValueFrom(this.dialog.open(DialogoPersonal, {
        data: { especialidades: catalogo['especialidades'] ?? [] },
        panelClass: 'dialogo-personal-panel', width: '680px',
        maxWidth: 'calc(100vw - 32px)', autoFocus: 'first-tabbable',
      }).afterClosed());
    } catch (e) {
      this.api.fallo(e);
    } finally {
      this.abriendo.set(false);
      liberar(); // Lee inmediatamente al cerrar, tanto al guardar como al cancelar.
    }
  }

  protected propio(u: Json): boolean { return Number(u['usuario_id']) === this.auth.usuario()?.id; }

  async abrirFicha(u: Json, lectura = true): Promise<void> {
    if (this.ocupado()) return;
    this.abriendo.set(true); const liberar = this.auto.pausar();
    try {
      const [r, catalogo] = await Promise.all([
        this.api.getEtag(`/api/usuarios/${u['usuario_id']}/ficha`), this.api.get('/api/usuarios/catalogos'),
      ]);
      if (this.destroyRef.destroyed) return;
      const cambiado = await firstValueFrom(this.dialog.open(DialogoUsuario, {
        data: { ficha:r.datos, etag:r.etag, especialidades:catalogo['especialidades'] ?? [], lectura, propio:this.propio(u) },
        width:'760px', maxWidth:'calc(100vw - 24px)', disableClose:true, ariaLabelledBy:'titulo-ficha',
      }).afterClosed());
      if (cambiado && this.propio(u)) await this.auth.refrescar();
    } catch (e) { this.api.fallo(e); }
    finally { this.abriendo.set(false); liberar(); }
  }

  async baja(u: Json): Promise<void> {
    if (this.ocupado() || this.propio(u) || !u['activo']) return;
    if (!confirm(`¿Dar de baja a ${u['nombre_completo']}? Se conservará su historial y podrás reactivar la cuenta.`)) return;
    await this.modificar(u, () => this.api.enviarEtag('DELETE', `/api/usuarios/${u['usuario_id']}`, null, u['etag']), 'Cuenta dada de baja');
  }

  private async modificar(usuario: Json, operacion: () => Promise<unknown>, mensaje: string): Promise<void> {
    if (this.ocupado() || this.destroyRef.destroyed) return;
    const id = Number(usuario['usuario_id']);
    if (!usuario['etag']) {
      this.api.ok('Actualiza la versión de la aplicación y consulta de nuevo el usuario.');
      this.auto.actualizar();
      return;
    }
    this.guardandoId.set(id);
    const liberar = this.auto.pausar(); // Cancela cualquier lectura anterior a la escritura.
    try {
      await this.api.ejecutar(operacion, mensaje);
    } finally {
      this.guardandoId.set(null);
      liberar(); // Nueva lectura; nunca se repite la escritura automáticamente.
    }
  }

  async activo(usuario: Json, activo: boolean): Promise<void> {
    const id = Number(usuario['usuario_id']);
    await this.modificar(usuario, () => this.api.patch(`/api/usuarios/${id}/estado`, { activo }, { ifMatch: usuario['etag'] }),
      activo ? 'Cuenta activada' : 'Cuenta desactivada (sesiones revocadas)');
  }
  async agregarRol(usuario: Json, select: HTMLSelectElement): Promise<void> {
    const rol = select.value;
    select.value = '';
    if (!rol || !this.disponibles(usuario).includes(rol)) return;
    const id = Number(usuario['usuario_id']);
    await this.modificar(usuario, () => this.api.enviarEtag('PUT', `/api/usuarios/${id}/roles`, { agregar: [rol] }, usuario['etag']),
      `Rol ${etiquetaRol(rol)} asignado`);
  }
  async quitarRol(usuario: Json, rol: string): Promise<void> {
    if (!rolesDe(usuario).includes(rol)) return;
    const id = Number(usuario['usuario_id']);
    await this.modificar(usuario, () => this.api.enviarEtag('PUT', `/api/usuarios/${id}/roles`, { quitar: [rol] }, usuario['etag']),
      `Rol ${etiquetaRol(rol)} retirado`);
  }
}

