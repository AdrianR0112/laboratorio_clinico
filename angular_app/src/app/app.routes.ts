import { Routes } from '@angular/router';

import {
  autenticadoGuard,
  rolGuard,
} from './core/guards';

import { Shell } from './layout/shell';
import { Login, SinAcceso } from './paginas/login';

export const routes: Routes = [
  {
    path: 'login',
    component: Login,
    title: 'Ingresar',
  },
  {
    path: 'sin-acceso',
    component: SinAcceso,
    title: 'Sin acceso',
  },
  {
    path: '',
    component: Shell,
    canActivate: [autenticadoGuard],
    children: [
      {
        path: '',
        pathMatch: 'full',
        redirectTo: 'inicio',
      },
      {
        path: 'inicio',
        canActivate: [rolGuard()],
        children: [],
      },

      // Laboratorista
      {
        path: 'laboratorio',
        canActivate: [rolGuard('LABORATORISTA')],
        loadComponent: () =>
          import('./paginas/laboratorio').then((m) => m.Trabajo),
        title: 'Lista de trabajo',
      },
      {
        path: 'laboratorio/validar',
        canActivate: [rolGuard('LABORATORISTA')],
        loadComponent: () =>
          import('./paginas/laboratorio').then((m) => m.PorValidar),
        title: 'Por validar',
      },
      {
        path: 'medico/agenda',
        canActivate: [rolGuard('MEDICO', 'ADMIN')],
        loadComponent: () =>
          import('./paginas/medico-agenda').then((m) => m.AgendaMedica),
        title: 'Agenda médica',
      },
      {
        path: 'laboratorio/pagos',
        canActivate: [rolGuard('LABORATORISTA')],
        loadComponent: () =>
          import('./paginas/laboratorio').then((m) => m.PagosVentanilla),
        title: 'Pagos',
      },
      {
        path: 'laboratorio/resultado/:detalle',
        canActivate: [rolGuard('LABORATORISTA')],
        loadComponent: () =>
          import('./paginas/resultado-form').then((m) => m.ResultadoForm),
        title: 'Registrar resultado',
      },

      // Médico
      {
        path: 'medico',
        canActivate: [rolGuard('MEDICO')],
        loadComponent: () =>
          import('./paginas/medico').then((m) => m.ResultadosMedico),
        title: 'Resultados',
      },
      {
        path: 'medico/tratamientos',
        canActivate: [rolGuard('MEDICO')],
        loadComponent: () =>
          import('./paginas/medico').then((m) => m.TratamientosMedico),
        title: 'Tratamientos',
      },

      // Compartidas
      {
        path: 'pacientes',
        canActivate: [rolGuard('MEDICO', 'LABORATORISTA', 'ADMIN')],
        loadComponent: () =>
          import('./paginas/pacientes').then((m) => m.Pacientes),
        title: 'Pacientes',
      },
      {
        path: 'pacientes/:id',
        canActivate: [rolGuard('MEDICO', 'LABORATORISTA', 'ADMIN')],
        loadComponent: () =>
          import('./paginas/pacientes').then((m) => m.PacienteFicha),
        title: 'Ficha del paciente',
      },
      {
        path: 'resultados/:id',
        canActivate: [
          rolGuard('MEDICO', 'LABORATORISTA', 'ADMIN'),
        ],
        loadComponent: () =>
          import('./paginas/detalles').then((m) => m.ResultadoDetalle),
        title: 'Resultado',
      },
      {
        path: 'tratamientos/:id',
        canActivate: [
          rolGuard('MEDICO', 'LABORATORISTA', 'ADMIN'),
        ],
        loadComponent: () =>
          import('./paginas/detalles').then((m) => m.TratamientoDetalle),
        title: 'Tratamiento',
      },
      {
        path: 'solicitudes/:id',
        canActivate: [
          rolGuard('MEDICO', 'LABORATORISTA', 'ADMIN'),
        ],
        loadComponent: () =>
          import('./paginas/detalles').then((m) => m.SolicitudDetalle),
        title: 'Solicitud',
      },

      // Administrador
      {
        path: 'admin',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/tablero').then((m) => m.Tablero),
        title: 'Tablero',
      },
      {
        path: 'admin/usuarios',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/usuarios').then((m) => m.Usuarios),
        title: 'Usuarios',
      },
      {
        path: 'admin/replicacion',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/replicacion').then((m) => m.Replicacion),
        title: 'Replicación',
      },
      {
        path: 'admin/notificaciones',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/notificaciones').then((m) => m.Notificaciones),
        title: 'Notificaciones',
      },
      {
        path: 'admin/auditoria',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/auditoria').then((m) => m.Auditoria),
        title: 'Auditoría',
      },
      {
        path: 'admin/catalogo',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/catalogo').then((m) => m.Catalogo),
        title: 'Catálogo de exámenes',
      },
      {
        path: 'admin/catalogo/:id',
        canActivate: [rolGuard('ADMIN')],
        loadComponent: () =>
          import('./paginas/catalogo').then((m) => m.ExamenEditor),
        title: 'Examen',
      },

      // Reportes
      {
        path: 'reportes',
        canActivate: [rolGuard('ADMIN', 'MEDICO', 'LABORATORISTA')],
        loadComponent: () =>
          import('./paginas/reportes').then((m) => m.Reportes),
        title: 'Reportes',
      },
    ],
  },
  {
    path: '**',
    redirectTo: '',
  },
];
