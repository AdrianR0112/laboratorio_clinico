import {
  CurrencyPipe,
  DatePipe,
  DecimalPipe,
  DOCUMENT,
} from '@angular/common';

import {
  HttpClient,
  HttpErrorResponse,
} from '@angular/common/http';

import {
  Component,
  DestroyRef,
  computed,
  inject,
  signal,
} from '@angular/core';

import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { MatIconModule } from '@angular/material/icon';
import { Router, RouterLink } from '@angular/router';

import {
  EMPTY,
  Observable,
  catchError,
  defer,
  distinctUntilChanged,
  exhaustMap,
  finalize,
  fromEvent,
  map,
  merge,
  startWith,
  switchMap,
  tap,
  timeout,
  timer,
} from 'rxjs';

import { AuthService } from '../core/auth.service';
import { API_BASE } from '../core/config';

interface Dashboard {
  pacientes_activos: number;
  citas_hoy: number;
  citas_pendientes: number;
  solicitudes_en_proceso: number;
  resultados_por_validar: number;
  resultados_publicados: number;
  ingresos_totales: number;
  pagos_fallidos: number;
  tratamientos_activos: number;
  notificaciones_pendientes: number;
  eventos_sin_replicar: number;

  ingresos_por_metodo: {
    metodo: string;
    pagos: number;
    total: number;
  }[];

  citas_por_estado: {
    estado: string;
    total: number;
  }[];

  examenes_top: {
    nombre: string;
    veces: number;
  }[];
}

@Component({
  selector: 'app-tablero',
  standalone: true,
  imports: [
    MatIconModule,
    RouterLink,
    CurrencyPipe,
    DecimalPipe,
    DatePipe,
  ],
  templateUrl: './tablero.html',
  styleUrl: './tablero.scss',
})
export class Tablero {
  private readonly http = inject(HttpClient);
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly documento = inject(DOCUMENT);
  private readonly destroyRef = inject(DestroyRef);

  // Puedes cambiar este valor para ajustar la frecuencia.
  private readonly intervaloMs = 15_000;

  private detenido = false;

  protected readonly datos = signal<Dashboard | null>(null);
  protected readonly consultando = signal(false);
  protected readonly error = signal('');

  protected readonly sinConexion = signal(false);
  protected readonly enPausa = signal(false);
  protected readonly sinPermiso = signal(false);

  protected readonly ultimaActualizacion = signal<Date | null>(null);

  protected readonly esqueletos = [1, 2, 3, 4];

  protected readonly estadoActualizacion = computed(() => {
    if (this.sinPermiso()) {
      return 'Acceso restringido';
    }

    if (this.sinConexion()) {
      return 'Sin conexión';
    }

    if (this.enPausa()) {
      return 'Actualización en pausa';
    }

    if (this.error()) {
      return 'Datos pendientes de actualizar';
    }

    if (this.consultando()) {
      return 'Consultando datos…';
    }

    return 'Actualización automática';
  });

  protected readonly principales = computed(() => {
    const d = this.datos();

    if (!d) {
      return [];
    }

    return [
      {
        titulo: 'Pacientes activos',
        valor: d.pacientes_activos,
        icono: 'groups',
        tono: 'azul',
        moneda: false,
        detalle: 'Registro actual',
      },
      {
        titulo: 'Citas de hoy',
        valor: d.citas_hoy,
        icono: 'event_available',
        tono: 'turquesa',
        moneda: false,
        detalle: 'Excluye las canceladas',
      },
      {
        titulo: 'Solicitudes en proceso',
        valor: d.solicitudes_en_proceso,
        icono: 'science',
        tono: 'violeta',
        moneda: false,
        detalle: 'Pagadas o en procesamiento',
      },
      {
        titulo: 'Ingresos acumulados',
        valor: d.ingresos_totales,
        icono: 'account_balance_wallet',
        tono: 'verde',
        moneda: true,
        detalle: 'Pagos aprobados · pruebas',
      },
    ];
  });

  protected readonly operacion = computed(() => {
    const d = this.datos();

    if (!d) {
      return [];
    }

    return [
      {
        titulo: 'Citas pendientes',
        valor: d.citas_pendientes,
        icono: 'pending_actions',
      },
      {
        titulo: 'Resultados por validar',
        valor: d.resultados_por_validar,
        icono: 'fact_check',
      },
      {
        titulo: 'Resultados publicados',
        valor: d.resultados_publicados,
        icono: 'task_alt',
      },
      {
        titulo: 'Tratamientos activos',
        valor: d.tratamientos_activos,
        icono: 'medication',
      },
    ];
  });

  protected readonly ingresos = computed(() => {
    const filas = this.datos()?.ingresos_por_metodo ?? [];

    const total = filas.reduce(
      (suma, fila) => suma + Number(fila.total),
      0,
    );

    return filas.map((fila) => ({
      ...fila,
      nombre: this.nombreMetodo(fila.metodo),
      porcentaje: this.porcentaje(Number(fila.total), total),
    }));
  });

  protected readonly totalCitas = computed(() =>
    (this.datos()?.citas_por_estado ?? []).reduce(
      (suma, fila) => suma + fila.total,
      0,
    ),
  );

  protected readonly citas = computed(() =>
    (this.datos()?.citas_por_estado ?? []).map((fila) => ({
      ...fila,
      nombre: this.nombreEstado(fila.estado),
      color: this.colorEstado(fila.estado),
      porcentaje: this.porcentaje(fila.total, this.totalCitas()),
    })),
  );

  protected readonly examenes = computed(() => {
    const filas = this.datos()?.examenes_top ?? [];

    const maximo = Math.max(
      0,
      ...filas.map((fila) => fila.veces),
    );

    return filas.map((fila) => ({
      ...fila,
      porcentaje: this.porcentaje(fila.veces, maximo),
    }));
  });

  constructor() {
    const ventana = this.documento.defaultView;

    if (!ventana) {
      return;
    }

    merge(
      fromEvent(this.documento, 'visibilitychange'),
      fromEvent(ventana, 'online'),
      fromEvent(ventana, 'offline'),
    )
      .pipe(
        startWith(null),

        map(() => {
          const visible =
            this.documento.visibilityState === 'visible';

          const conectado = ventana.navigator.onLine;

          this.enPausa.set(!visible);
          this.sinConexion.set(!conectado);

          return visible && conectado;
        }),

        distinctUntilChanged(),

        switchMap((activo) =>
          activo
            ? timer(0, this.intervaloMs).pipe(
                // Si una petición sigue pendiente, no inicia otra.
                exhaustMap(() =>
                  this.detenido ? EMPTY : this.consultar(),
                ),
              )
            : EMPTY,
        ),

        // Cancela temporizadores y peticiones al salir del tablero.
        takeUntilDestroyed(this.destroyRef),
      )
      .subscribe();
  }

  private consultar(): Observable<Dashboard> {
    return defer(() => {
      this.consultando.set(true);

      // Usa el HttpClient normal: conserva el interceptor JWT existente.
      return this.http.get<Dashboard>(
        API_BASE + '/api/admin/dashboard',
      );
    }).pipe(
      timeout(30_000),

      tap((datos) => {
        this.datos.set(datos);
        this.ultimaActualizacion.set(new Date());
        this.error.set('');
      }),

      catchError((error: unknown) => {
        if (
          error instanceof HttpErrorResponse &&
          error.status === 401
        ) {
          // El interceptor ya intentó renovar la sesión.
          this.detenido = true;
          this.auth.limpiar();

          void this.router.navigate(['/login'], {
            queryParams: { volver: '/admin' },
          });
        } else if (
          error instanceof HttpErrorResponse &&
          error.status === 403
        ) {
          this.detenido = true;
          this.sinPermiso.set(true);

          this.datos.set(null);
          this.ultimaActualizacion.set(null);

          this.error.set(
            'Tu cuenta ya no tiene permiso para consultar el tablero.',
          );
        } else {
          const mensaje =
            error instanceof HttpErrorResponse &&
            error.status === 503
              ? 'La base principal o el servicio no están disponibles.'
              : 'No se pudo obtener una actualización del tablero.';

          this.error.set(
            mensaje + ' Se reintentará automáticamente.',
          );
        }

        // Una consulta fallida no termina el ciclo de actualización.
        return EMPTY;
      }),

      finalize(() => this.consultando.set(false)),
    );
  }

  private porcentaje(valor: number, total: number): number {
    return total > 0
      ? Math.max(0, Math.min(100, (valor / total) * 100))
      : 0;
  }

  private nombreMetodo(metodo: string): string {
    const nombres: Record<string, string> = {
      QR: 'Código QR',
      TRANSFERENCIA: 'Transferencia',
      EFECTIVO: 'Efectivo',
      STRIPE_TEST: 'Stripe · pruebas',
      PAYPAL_SANDBOX: 'PayPal · simulado',
      MERCADOPAGO_TEST: 'Mercado Pago · simulado',
    };

    return nombres[metodo] ?? metodo;
  }

  private nombreEstado(estado: string): string {
    const nombres: Record<string, string> = {
      RESERVADA: 'Reservadas',
      CONFIRMADA: 'En consulta',
      ATENDIDA: 'Atendidas',
      CANCELADA: 'Canceladas',
      NO_ASISTIO: 'No asistió',
    };

    return nombres[estado] ?? estado;
  }

  private colorEstado(estado: string): string {
    const colores: Record<string, string> = {
      RESERVADA: '#d69a20',
      CONFIRMADA: '#3278d5',
      ATENDIDA: '#16857b',
      CANCELADA: '#d05d70',
      NO_ASISTIO: '#8795a8',
    };

    return colores[estado] ?? '#697586';
  }
}
