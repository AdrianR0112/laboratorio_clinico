import { Component, computed, HostListener, inject, signal } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { MatListModule } from '@angular/material/list';
import { MatMenuModule } from '@angular/material/menu';
import { MatSidenavModule } from '@angular/material/sidenav';
import { MatToolbarModule } from '@angular/material/toolbar';
import { AuthService } from '../core/auth.service';
import { NOMBRE_APP } from '../core/config';
import { EstadoSistema } from '../core/estado-sistema';

interface Item { etiqueta: string; icono: string; ruta: string; }

const MENUS: Record<string, Item[]> = {
  LABORATORISTA: [
    { etiqueta: 'Lista de trabajo', icono: 'biotech', ruta: '/laboratorio' },
    { etiqueta: 'Por validar', icono: 'fact_check', ruta: '/laboratorio/validar' },
    { etiqueta: 'Agenda del día', icono: 'calendar_month', ruta: '/laboratorio/agenda' },
    { etiqueta: 'Verificación de pagos', icono: 'point_of_sale', ruta: '/laboratorio/pagos' },
    { etiqueta: 'Pacientes', icono: 'groups', ruta: '/pacientes' },
    { etiqueta: 'Reportes', icono: 'summarize', ruta: '/reportes' },
  ],
  MEDICO: [
    { etiqueta: 'Resultados', icono: 'science', ruta: '/medico' },
    { etiqueta: 'Pacientes', icono: 'groups', ruta: '/pacientes' },
    { etiqueta: 'Tratamientos', icono: 'medication', ruta: '/medico/tratamientos' },
    { etiqueta: 'Reportes', icono: 'summarize', ruta: '/reportes' },
  ],
  ADMIN: [
    { etiqueta: 'Tablero', icono: 'dashboard', ruta: '/admin' },
    { etiqueta: 'Usuarios y roles', icono: 'manage_accounts', ruta: '/admin/usuarios' },
    { etiqueta: 'Catálogo de exámenes', icono: 'science', ruta: '/admin/catalogo' },
    { etiqueta: 'Reportes', icono: 'summarize', ruta: '/reportes' },
    { etiqueta: 'Replicación y operación', icono: 'sync', ruta: '/admin/replicacion' },
    { etiqueta: 'Notificaciones', icono: 'mail', ruta: '/admin/notificaciones' },
    { etiqueta: 'Auditoría y logs', icono: 'policy', ruta: '/admin/auditoria' },
  ],
};

@Component({
  selector: 'app-shell',
  imports: [RouterOutlet, RouterLink, RouterLinkActive, MatSidenavModule, MatToolbarModule, MatListModule,
            MatIconModule, MatButtonModule, MatMenuModule],
  template: `
    <mat-sidenav-container class="contenedor">
      <mat-sidenav #nav [mode]="ancho() ? 'side' : 'over'" [opened]="ancho()" class="lateral">
        <div class="marca"><mat-icon>biotech</mat-icon><span>{{ nombre }}</span></div>
        <mat-nav-list>
          @for (i of menu(); track i.ruta) {
            <a mat-list-item (click)="ancho() || nav.close()" [routerLink]="i.ruta" routerLinkActive="activo" [routerLinkActiveOptions]="{ exact: true }">
              <mat-icon matListItemIcon>{{ i.icono }}</mat-icon>
              <span matListItemTitle>{{ i.etiqueta }}</span>
            </a>
          }
        </mat-nav-list>
      </mat-sidenav>
      <mat-sidenav-content>
        <mat-toolbar class="barra">
          @if (!ancho()) { <button mat-icon-button (click)="nav.toggle()"><mat-icon>menu</mat-icon></button> }
          <span class="rol">{{ rolTexto() }}</span>
          <span class="espacio"></span>
          <button mat-button [matMenuTriggerFor]="m"><mat-icon>account_circle</mat-icon> {{ auth.usuario()?.nombre }}</button>
          <mat-menu #m="matMenu">
            <button mat-menu-item disabled>{{ auth.usuario()?.email }}</button>
            <button mat-menu-item (click)="auth.logout()"><mat-icon>logout</mat-icon>Cerrar sesión</button>
          </mat-menu>
        </mat-toolbar>
        @if (estado.contingencia()) {
          <div class="banner"><mat-icon>cloud_off</mat-icon>
            Modo contingencia: la base principal no está disponible. Se muestran datos replicados (solo lectura).
            <button mat-button (click)="estado.contingencia.set(false)">Ocultar</button>
          </div>
        }
        <main class="pagina"><router-outlet /></main>
      </mat-sidenav-content>
    </mat-sidenav-container>`,
  styles: `
    .contenedor { height: 100vh; }
    .lateral { width: 250px; border-right: 1px solid var(--mat-sys-outline-variant); }
    .marca { display: flex; gap: 8px; align-items: center; padding: 18px 16px; font-weight: 600; font-size: 14px; }
    .activo { background: var(--mat-sys-secondary-container); }
    .barra { background: var(--mat-sys-surface-container); position: sticky; top: 0; z-index: 2; }
    .espacio { flex: 1; } .rol { font-size: 16px; }
    .banner { display: flex; gap: 8px; align-items: center; background: #fff3cd; color: #5c4400; padding: 8px 16px; }
    .pagina { padding: 20px 24px; max-width: 1250px; overflow-x: auto; }
    @media (max-width: 600px) { .pagina { padding: 12px; } .rol { display: none; } }`,
})
export class Shell {
  protected auth = inject(AuthService);
  protected estado = inject(EstadoSistema);
  protected nombre = NOMBRE_APP;
  protected ancho = signal(window.innerWidth >= 900);
  @HostListener('window:resize') protected redimensionar() { this.ancho.set(window.innerWidth >= 900); }
  protected menu = computed(() => MENUS[this.auth.rol() ?? ''] ?? []);
  protected rolTexto = computed(() => ({ ADMIN: 'Administración', MEDICO: 'Médico tratante', LABORATORISTA: 'Laboratorio' } as any)[this.auth.rol() ?? ''] ?? '');
}
