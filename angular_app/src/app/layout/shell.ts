import { Component, computed, HostListener, inject, signal } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { MatMenuModule } from '@angular/material/menu';
import { MatSidenavModule } from '@angular/material/sidenav';
import { MatToolbarModule } from '@angular/material/toolbar';
import { AuthService } from '../core/auth.service';
import { NOMBRE_APP } from '../core/config';
import { EstadoSistema } from '../core/estado-sistema';

interface Item {
  etiqueta: string;
  icono: string;
  ruta: string;
}

const MENUS: Record<string, Item[]> = {
  LABORATORISTA: [
    { etiqueta: 'Lista de trabajo', icono: 'biotech', ruta: '/laboratorio' },
    { etiqueta: 'Por validar', icono: 'fact_check', ruta: '/laboratorio/validar' },
    { etiqueta: 'Verificación de pagos', icono: 'point_of_sale', ruta: '/laboratorio/pagos' },
    { etiqueta: 'Pacientes', icono: 'groups', ruta: '/pacientes' },
    { etiqueta: 'Reportes', icono: 'summarize', ruta: '/reportes' },
  ],
  MEDICO: [
    { etiqueta: 'Agenda médica', icono: 'calendar_month', ruta: '/medico/agenda' },
    { etiqueta: 'Resultados', icono: 'science', ruta: '/medico' },
    { etiqueta: 'Pacientes', icono: 'groups', ruta: '/pacientes' },
    { etiqueta: 'Tratamientos', icono: 'medication', ruta: '/medico/tratamientos' },
    { etiqueta: 'Reportes', icono: 'summarize', ruta: '/reportes' },
  ],
  ADMIN: [
    { etiqueta: 'Agenda médica', icono: 'calendar_month', ruta: '/medico/agenda' },
    { etiqueta: 'Tablero', icono: 'dashboard', ruta: '/admin' },
    { etiqueta: 'Usuarios y roles', icono: 'manage_accounts', ruta: '/admin/usuarios' },
    { etiqueta: 'Catálogo de exámenes', icono: 'science', ruta: '/admin/catalogo' },
    { etiqueta: 'Reportes', icono: 'summarize', ruta: '/reportes' },
    { etiqueta: 'Replicación y operación', icono: 'sync', ruta: '/admin/replicacion' },
    { etiqueta: 'Notificaciones', icono: 'mail', ruta: '/admin/notificaciones' },
    { etiqueta: 'Auditoría y logs', icono: 'policy', ruta: '/admin/auditoria' },
  ],
};

const ROLES: Record<string, string> = {
  ADMIN: 'Administración',
  MEDICO: 'Médico tratante',
  LABORATORISTA: 'Laboratorio',
};

@Component({
  selector: 'app-shell',
  imports: [
    RouterOutlet,
    RouterLink,
    RouterLinkActive,
    MatSidenavModule,
    MatToolbarModule,
    MatIconModule,
    MatButtonModule,
    MatMenuModule,
  ],
  template: `
    <mat-sidenav-container class="contenedor">
      <mat-sidenav
        #nav
        [mode]="ancho() ? 'side' : 'over'"
        [opened]="ancho()"
        class="lateral"
      >
        <div class="marca">
          <div class="marca-icono" aria-hidden="true">
            <mat-icon>biotech</mat-icon>
          </div>
          <span class="marca-nombre">{{ nombre }}</span>
        </div>

        <div class="nav-etiqueta">Navegación principal</div>

        <nav class="menu" aria-label="Navegación principal">
          @for (i of menu(); track i.ruta) {
            <a
              class="enlace"
              (click)="ancho() || nav.close()"
              [routerLink]="i.ruta"
              routerLinkActive="activo"
              [routerLinkActiveOptions]="{ exact: true }"
              ariaCurrentWhenActive="page"
            >
              <span class="enlace-icono" aria-hidden="true">
                <mat-icon>{{ i.icono }}</mat-icon>
              </span>
              <span class="enlace-texto">{{ i.etiqueta }}</span>
              <mat-icon class="enlace-flecha" aria-hidden="true">
                chevron_right
              </mat-icon>
            </a>
          }
        </nav>
      </mat-sidenav>

      <mat-sidenav-content class="contenido">
        <mat-toolbar class="barra">
          @if (!ancho()) {
            <button
              mat-icon-button
              class="boton-menu"
              aria-label="Abrir menú de navegación"
              (click)="nav.toggle()"
            >
              <mat-icon>menu</mat-icon>
            </button>
          }

          <div class="contexto">
            <span class="contexto-superior">Laboratorio Clínico</span>
            <span class="rol">{{ rolTexto() }}</span>
          </div>

          <span class="espacio"></span>

          <button
            mat-button
            class="usuario"
            [matMenuTriggerFor]="m"
            aria-label="Abrir menú de usuario"
          >
            <mat-icon aria-hidden="true">account_circle</mat-icon>
            <span>{{ auth.usuario()?.nombre }}</span>
            <mat-icon class="usuario-flecha" aria-hidden="true">
              expand_more
            </mat-icon>
          </button>

          <mat-menu #m="matMenu">
            <button mat-menu-item disabled>
              {{ auth.usuario()?.email }}
            </button>
            <button mat-menu-item (click)="auth.logout()">
              <mat-icon>logout</mat-icon>
              <span>Cerrar sesión</span>
            </button>
          </mat-menu>
        </mat-toolbar>

        @if (estado.contingencia()) {
          <div class="banner">
            <mat-icon aria-hidden="true">cloud_off</mat-icon>
            <span>
              Modo contingencia: la base principal no está disponible. Se
              muestran datos replicados (solo lectura).
            </span>
            <button mat-button (click)="estado.contingencia.set(false)">
              Ocultar
            </button>
          </div>
        }

        <main class="pagina">
          <router-outlet />
        </main>
      </mat-sidenav-content>
    </mat-sidenav-container>
  `,
  styles: `
    :host {
      display: block;
    }

    .contenedor {
      height: 100vh;
      height: 100dvh;
      background: #f3f6fa;
    }

    .lateral {
      width: 286px;
      border-right: 1px solid #e2e9f1;
      background: #ffffff;
    }

    .marca {
      display: flex;
      align-items: center;
      gap: 12px;
      min-height: 82px;
      padding: 18px 20px;
      border-bottom: 1px solid #eef2f6;
    }

    .marca-icono {
      display: grid;
      flex: 0 0 42px;
      width: 42px;
      height: 42px;
      place-items: center;
      border-radius: 13px;
      background: linear-gradient(145deg, #10385b 0%, #145e80 65%, #147f83 100%);
      color: #ffffff;
      box-shadow: 0 5px 12px rgb(16 56 91 / 18%);
    }

    .marca-icono mat-icon {
      width: 23px;
      height: 23px;
      font-size: 23px;
    }

    .marca-nombre {
      color: #18324b;
      font-size: 14px;
      font-weight: 700;
      line-height: 1.35;
    }

    .nav-etiqueta {
      margin: 24px 20px 10px;
      color: #738294;
      font-size: 10px;
      font-weight: 700;
      letter-spacing: 0.11em;
      text-transform: uppercase;
    }

    .menu {
      display: grid;
      gap: 5px;
      padding: 0 12px;
    }

    .enlace {
      position: relative;
      display: flex;
      min-height: 48px;
      align-items: center;
      gap: 12px;
      padding: 0 12px;
      border-radius: 13px;
      color: #42566b;
      font-size: 14px;
      font-weight: 500;
      text-decoration: none;
      transition:
        background-color 160ms ease,
        color 160ms ease,
        transform 160ms ease;
    }

    .enlace:hover {
      transform: translateX(2px);
      background: #f8fafc;
      color: #18324b;
    }

    .enlace-icono {
      display: grid;
      flex: 0 0 34px;
      width: 34px;
      height: 34px;
      place-items: center;
      border-radius: 10px;
      color: #687b8e;
      transition:
        background-color 160ms ease,
        color 160ms ease;
    }

    .enlace-icono mat-icon {
      width: 21px;
      height: 21px;
      font-size: 21px;
    }

    .enlace-texto {
      min-width: 0;
      flex: 1;
    }

    .enlace-flecha {
      width: 18px;
      height: 18px;
      margin-left: auto;
      color: #175cd3;
      font-size: 18px;
      opacity: 0;
      transform: translateX(-3px);
      transition:
        opacity 160ms ease,
        transform 160ms ease;
    }

    .enlace:hover .enlace-flecha,
    .enlace.activo .enlace-flecha {
      opacity: 0.8;
      transform: translateX(0);
    }

    .enlace.activo {
      background: #ebf3fd;
      color: #175cd3;
      font-weight: 700;
    }

    .enlace.activo::before {
      position: absolute;
      top: 10px;
      bottom: 10px;
      left: 0;
      width: 3px;
      border-radius: 0 3px 3px 0;
      background: #175cd3;
      content: '';
    }

    .enlace.activo .enlace-icono {
      background: #ffffff;
      color: #175cd3;
    }

    .barra {
      position: sticky;
      z-index: 2;
      top: 0;
      display: flex;
      min-height: 68px;
      padding: 0 24px;
      border-bottom: 1px solid #e2e9f1;
      background: #ffffff;
      box-shadow: 0 3px 12px rgb(24 50 75 / 4%);
    }

    .contexto {
      display: flex;
      flex-direction: column;
      justify-content: center;
      gap: 2px;
      line-height: 1.2;
    }

    .contexto-superior {
      color: #738294;
      font-size: 11px;
      font-weight: 500;
    }

    .rol {
      color: #18324b;
      font-size: 15px;
      font-weight: 700;
    }

    .espacio {
      flex: 1;
    }

    .usuario {
      max-width: 260px;
      border: 1px solid #e2e9f1;
      border-radius: 12px;
      color: #18324b;
    }

    .usuario span {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    .usuario mat-icon:first-child {
      color: #175cd3;
    }

    .usuario-flecha {
      width: 18px;
      height: 18px;
      margin-left: 4px;
      color: #687b8e;
      font-size: 18px;
    }

    .boton-menu {
      margin-right: 10px;
      color: #175cd3;
    }

    .banner {
      display: flex;
      align-items: center;
      gap: 10px;
      padding: 10px 20px;
      border-bottom: 1px solid #f0dba9;
      background: #fff8eb;
      color: #78571c;
      font-size: 13px;
    }

    .banner mat-icon {
      flex: 0 0 auto;
    }

    .banner span {
      flex: 1;
    }

    .pagina {
      box-sizing: border-box;
      width: 100%;
      max-width: 1480px;
      min-height: calc(100% - 68px);
      margin: 0 auto;
      padding: 26px 30px;
      overflow-x: auto;
    }

    @media (max-width: 700px) {
      .lateral {
        width: min(286px, 86vw);
      }

      .barra {
        min-height: 60px;
        padding: 0 12px;
      }

      .usuario {
        max-width: 48px;
        padding: 0 8px;
      }

      .usuario span,
      .usuario-flecha {
        display: none;
      }

      .pagina {
        min-height: calc(100% - 60px);
        padding: 18px 14px;
      }

      .banner {
        align-items: flex-start;
        padding: 10px 12px;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      *,
      *::before,
      *::after {
        scroll-behavior: auto !important;
        transition-duration: 0.01ms !important;
      }
    }
  `,
})
export class Shell {
  protected auth = inject(AuthService);
  protected estado = inject(EstadoSistema);
  protected nombre = NOMBRE_APP;
  protected ancho = signal(window.innerWidth >= 900);

  @HostListener('window:resize')
  protected redimensionar() {
    this.ancho.set(window.innerWidth >= 900);
  }

  protected menu = computed(() => MENUS[this.auth.rol() ?? ''] ?? []);
  protected rolTexto = computed(() => ROLES[this.auth.rol() ?? ''] ?? '');
}