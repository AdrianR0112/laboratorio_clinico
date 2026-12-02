import { Component, QueryList, ViewChildren, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { ApiError, ApiService, Json } from '../core/api.service';
import { CampoDirective, validarCampos } from '../shared/campo.directive';

@Component({
  selector: 'app-dialogo-usuario',
  imports: [FormsModule, MatIconModule, CampoDirective],
  templateUrl: './dialogo-usuario.html',
  styleUrl: './dialogo-usuario.scss',
})
export class DialogoUsuario {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
  private api = inject(ApiService);
  private ref = inject(MatDialogRef<DialogoUsuario>);
  protected data = inject<{ ficha: Json; etag: string | null; especialidades: Json[]; lectura: boolean; propio: boolean }>(MAT_DIALOG_DATA);
  protected f: Json = structuredClone(this.data.ficha);
  protected etag = this.data.etag;
  protected guardando = signal(false);
  protected conflicto = signal(false);
  protected error = signal('');
  protected roles = ['ADMIN', 'MEDICO', 'LABORATORISTA', 'PACIENTE'];
  protected etiquetas: Record<string,string> = { ADMIN:'Administrador', MEDICO:'Médico', LABORATORISTA:'Laboratorista', PACIENTE:'Paciente' };
  private inicial = JSON.stringify(this.f);

  protected bloqueado(): boolean { return this.data.lectura || this.guardando() || this.conflicto(); }
  protected nuevoRol: string | null = null;
  protected nuevoEspecialidad: number | null = null;
  protected nuevoRegistro = '';
  protected nuevoArea = '';

  protected rolActual(): string { return this.f['roles_lista'][0] ?? ''; }

  protected puedeCambiarRol(): boolean {
    return !this.data.lectura && !this.data.propio && ['ADMIN', 'MEDICO', 'LABORATORISTA'].includes(this.rolActual());
  }

  protected rolesDestino(): string[] {
    return ['MEDICO', 'LABORATORISTA', 'ADMIN'].filter(r => r !== this.rolActual());
  }

  /** Pide datos profesionales solo si la cuenta todavía no tiene ficha de ese tipo. */
  protected pideDatos(rol: string): boolean {
    return this.nuevoRol === rol && !this.f['perfiles'].some((p: Json) => p['tipo'] === rol);
  }

  protected async cambiarRolCuenta(): Promise<void> {
    if (this.bloqueado() || !this.nuevoRol) return;
    if (!this.etag) { this.error.set('Falta la versión de la cuenta. Cierra y vuelve a abrir la ficha.'); return; }
    if (JSON.stringify(this.f) !== this.inicial) {
      this.error.set('Guarda o descarta los cambios de la ficha antes de cambiar el rol.'); return;
    }
    if (this.pideDatos('MEDICO') && !this.nuevoEspecialidad) { this.error.set('Elige la especialidad.'); return; }
    if ((this.pideDatos('MEDICO') || this.pideDatos('LABORATORISTA'))
        && !/^[A-Za-z0-9._/-]{3,30}$/.test(this.nuevoRegistro.trim())) {
      this.error.set('El registro profesional debe tener entre 3 y 30 caracteres, sin espacios.'); return;
    }
    const de = this.etiquetas[this.rolActual()], a = this.etiquetas[this.nuevoRol];
    if (!confirm(`¿Cambiar el rol de ${de} a ${a}? El rol anterior se reemplaza y la persona deberá volver a iniciar sesión.`)) return;

    this.guardando.set(true); this.ref.disableClose = true; this.error.set('');
    try {
      await this.api.enviarEtag('PUT', `/api/usuarios/${this.f['usuario_id']}/rol`, {
        rol: this.nuevoRol,
        especialidad_id: this.pideDatos('MEDICO') ? Number(this.nuevoEspecialidad) : null,
        registro_profesional: this.pideDatos('MEDICO') || this.pideDatos('LABORATORISTA') ? this.nuevoRegistro.trim() : null,
        area: this.pideDatos('LABORATORISTA') ? (this.nuevoArea.trim() || null) : null,
      }, this.etag);
      this.api.ok(`Rol cambiado a ${a}`);
      this.ref.close(true);
    } catch (e) {
      if (e instanceof ApiError && (e.conflictoConcurrencia || e.status === 428)) {
        this.conflicto.set(true);
        this.error.set('Otra sesión modificó esta cuenta. Carga la versión actual antes de cambiar el rol.');
      } else {
        this.error.set(e instanceof Error ? e.message : 'No se pudo cambiar el rol.');
      }
    } finally { this.guardando.set(false); }
  }
  protected cerrar(): void {
    if (this.guardando()) return;
    if (!this.data.lectura && JSON.stringify(this.f) !== this.inicial && !confirm('Hay cambios sin guardar. ¿Quieres descartarlos y cerrar?')) return;
    this.ref.close();
  }
  protected async recargar(): Promise<void> {
    if (this.guardando() || !confirm('Se descartará este borrador y se cargarán los datos actuales. ¿Continuar?')) return;
    this.guardando.set(true); this.ref.disableClose = true;
    try {
      const r = await this.api.getEtag(`/api/usuarios/${this.f['usuario_id']}/ficha`);
      this.f = structuredClone(r.datos); this.etag = r.etag;
      this.inicial = JSON.stringify(this.f); this.conflicto.set(false); this.error.set('');
    } catch (e) { this.error.set(e instanceof Error ? e.message : 'No se pudo consultar la cuenta.'); }
    finally { this.guardando.set(false); }
  }
  protected async guardar(): Promise<void> {
    if (this.bloqueado() || !validarCampos(this.campos)) return;
    if (!this.etag) { this.error.set('Falta la versión de la cuenta. Cierra y vuelve a abrir la ficha.'); return; }
    if (!this.f['roles_lista'].length) { this.error.set('Selecciona al menos un rol.'); return; }
    const perfiles = this.f['perfiles'].map((p: Json) => ({
      tipo:p['tipo'], id:p['id'], cedula:p['cedula'], nombres:String(p['nombres']).trim(),
      apellidos:String(p['apellidos']).trim(), telefono:p['telefono'] || null,
      especialidad_id:p['tipo']==='MEDICO' ? Number(p['especialidad_id']) : null,
      registro_profesional:p['tipo']==='PACIENTE' ? null : p['registro_profesional'],
      area:p['tipo']==='LABORATORISTA' ? (p['area'] || null) : null,
    }));
    this.guardando.set(true); this.ref.disableClose = true; this.error.set('');
    try {
      await this.api.enviarEtag('PUT', `/api/usuarios/${this.f['usuario_id']}`, {
        email:String(this.f['email']).trim().toLowerCase(), activo:!!this.f['activo'], roles:this.f['roles_lista'], perfiles,
      }, this.etag);
      this.api.ok('Usuario actualizado'); this.ref.close(true);
    } catch (e) {
      if (e instanceof ApiError && (e.conflictoConcurrencia || e.status===428)) {
        this.conflicto.set(true);
        this.error.set('Otra sesión modificó esta cuenta. Tu borrador se conserva; carga la versión actual antes de volver a editar.');
      } else {
        this.error.set(e instanceof Error ? e.message : 'No se pudo guardar.');
      }
    } finally { this.guardando.set(false); }
  }
}
