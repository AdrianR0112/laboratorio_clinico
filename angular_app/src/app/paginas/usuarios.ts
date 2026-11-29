import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialog, MatDialogRef } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { firstValueFrom } from 'rxjs';
import { ApiService, Json, Pagina } from '../core/api.service';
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
  imports: [FormsModule, MatIconModule],
  templateUrl: './dialogo-personal.html',
  styleUrl: './dialogo-personal.scss',
})
export class DialogoPersonal {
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
    if (this.enviando() || !this.valido()) return;
    this.enviando.set(true);
    this.ref.disableClose = true;
    const cuerpo: Json = {};
    for (const [clave, valor] of Object.entries(this.f)) {
      if (valor !== '' && valor !== null) cuerpo[clave] = valor;
    }
    const ok = await this.api.ejecutar(() => this.api.post('/api/usuarios/personal', cuerpo), 'Personal creado');
    this.enviando.set(false);
    this.ref.disableClose = false;
    if (ok) this.ref.close(true);
  }

  private valido(): boolean {
    const f = this.f;
    const errores: Record<string, string> = {};
    if (!f.nombres.trim()) errores['nombres'] = 'Ingresa los nombres.';
    if (!f.apellidos.trim()) errores['apellidos'] = 'Ingresa los apellidos.';
    if (!/^\d{10}(\d{3})?$/.test(f.cedula.trim())) errores['cedula'] = 'Usa 10 dígitos, o 13 si es RUC.';
    if (f.telefono.trim() && !/^0\d{8,9}$/.test(f.telefono.trim())) errores['telefono'] = 'Ejemplo: 0991234567.';
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(f.email.trim())) errores['email'] = 'Ingresa un correo válido.';
    if (!/^(?=.*[a-z])(?=.*[A-Z])(?=.*\d).{8,128}$/.test(f.password)) {
      errores['password'] = 'Mínimo 8 caracteres, con mayúscula, minúscula y número.';
    }
    if (f.rol === 'MEDICO' && !f.especialidad_id) errores['especialidad_id'] = 'Elige una especialidad.';
    if (f.rol !== 'ADMIN' && f.registro_profesional.trim().length < 3) {
      errores['registro_profesional'] = 'Mínimo 3 caracteres.';
    }
    this.errores.set(errores);
    return Object.keys(errores).length === 0;
  }
}

@Component({
  selector: 'app-usuarios',
  imports: [FormsModule, MatIconModule, MatProgressBarModule],
  templateUrl: './usuarios.html',
  styleUrl: './usuarios.scss',
})
export class Usuarios {
  private api = inject(ApiService);
  private dialog = inject(MatDialog);
  protected roles = ROLES;
  protected buscar = '';
  protected rol = '';
  protected items = signal<Json[]>([]);
  protected total = signal(0);
  protected cargando = signal(false);
  protected guardandoId = signal<number | null>(null);
  protected fh = fechaHora;
  protected etiqueta = etiquetaRol;
  protected iniciales = inicialesDe;
  protected listaRoles = rolesDe;

  protected resumen = computed(() => {
    const lista = this.items();
    const cuenta = (codigo: string) => lista.filter((usuario) => rolesDe(usuario).includes(codigo)).length;
    return {
      total: this.total(),
      medicos: cuenta('MEDICO'),
      laboratoristas: cuenta('LABORATORISTA'),
      administradores: cuenta('ADMIN'),
      activos: lista.filter((usuario) => usuario['activo']).length,
    };
  });

  constructor() {
    this.cargar();
  }

  protected rolPrincipal(usuario: Json): string {
    return rolesDe(usuario)[0] ?? 'PACIENTE';
  }

  protected disponibles(usuario: Json): readonly string[] {
    const asignados = new Set(rolesDe(usuario));
    return this.roles.filter((rol) => !asignados.has(rol));
  }

  async cargar() {
    this.cargando.set(true);
    try {
      const pagina = await this.api.get<Pagina>('/api/usuarios', { buscar: this.buscar, rol: this.rol, size: 100 });
      this.items.set(pagina.items);
      this.total.set(pagina.total);
    } catch (e) {
      this.api.fallo(e);
    }
    this.cargando.set(false);
  }

  async nuevo() {
    try {
      const catalogo = await this.api.get('/api/usuarios/catalogos');
      const ok = await firstValueFrom(
        this.dialog.open(DialogoPersonal, {
          data: { especialidades: catalogo['especialidades'] ?? [] },
          panelClass: 'dialogo-personal-panel',
          width: '680px',
          maxWidth: 'calc(100vw - 32px)',
          autoFocus: 'first-tabbable',
        }).afterClosed(),
      );
      if (ok) await this.cargar();
    } catch (e) {
      this.api.fallo(e);
    }
  }

  async activo(usuario: Json, activo: boolean) {
    const id = Number(usuario['usuario_id']);
    if (this.guardandoId() === id) return;
    this.guardandoId.set(id);
    await this.api.ejecutar(
      () => this.api.patch(`/api/usuarios/${id}/estado`, { activo }),
      activo ? 'Cuenta activada' : 'Cuenta desactivada (sesiones revocadas)',
    );
    this.guardandoId.set(null);
    await this.cargar();
  }

  async agregarRol(usuario: Json, select: HTMLSelectElement) {
    const rol = select.value;
    select.value = '';
    if (!rol) return;
    await this.api.ejecutar(
      () => this.api.put(`/api/usuarios/${usuario['usuario_id']}/roles`, { agregar: [rol] }),
      `Rol ${etiquetaRol(rol)} asignado`,
    );
    await this.cargar();
  }

  async quitarRol(usuario: Json, rol: string) {
    await this.api.ejecutar(
      () => this.api.put(`/api/usuarios/${usuario['usuario_id']}/roles`, { quitar: [rol] }),
      `Rol ${etiquetaRol(rol)} retirado`,
    );
    await this.cargar();
  }
}
