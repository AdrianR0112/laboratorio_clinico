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
  protected tiene(rol: string): boolean { return this.f['roles_lista'].includes(rol); }
  protected permite(rol: string): boolean {
    return rol === 'ADMIN' || this.tiene(rol) || this.f['perfiles'].some((p: Json) => p['tipo'] === rol);
  }
  protected cambiarRol(rol: string, marcado: boolean): void {
    if (this.bloqueado() || !this.permite(rol) || (this.data.propio && rol === 'ADMIN')) return;
    const actuales = new Set<string>(this.f['roles_lista']);
    marcado ? actuales.add(rol) : actuales.delete(rol);
    this.f['roles_lista'] = [...actuales];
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
