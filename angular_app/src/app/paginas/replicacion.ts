import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
import { rangoFechas } from '../shared/reglas-entrada';
import { DecimalPipe, DOCUMENT } from '@angular/common';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import {
    Component,
    DestroyRef,
    computed,
    inject,
    signal,
} from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { MatIconModule } from '@angular/material/icon';
import {
    EMPTY,
    Observable,
    Subject,
    catchError,
    distinctUntilChanged,
    exhaustMap,
    forkJoin,
    fromEvent,
    map,
    merge,
    of,
    startWith,
    switchMap,
    tap,
    timeout,
    timer,
} from 'rxjs';
import { ApiService } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { API_BASE } from '../core/config';
import { Router } from '@angular/router';
import { fechaHora, hoyIso } from '../shared/formato';

interface ResumenDestinoRaw {
    destino: string;
    sincronizados: number | null;
    pendientes: number | null;
    con_error: number | null;
    fallidos: number | null;
    pendiente_mas_antiguo: string | null;
    ultima_sincronizacion: string | null;
    lag_promedio_ms: number | null;
}

interface SyncEjecucion {
    id: number;
    destino: string;
    instancia_worker: string | null;
    inicio: string;
    fin: string | null;
    leidos: number;
    exitosos: number;
    fallidos: number;
    desde_outbox_id: number | null;
    hasta_outbox_id: number | null;
    estado: string;
    mensaje: string | null;
}

interface BreakerEstado {
    modo: string;
    circuito_abierto: boolean;
    caido_desde: string | null;
    ultimo_error: string | null;
}

interface ReplicacionResponse {
    resumen: ResumenDestinoRaw[];
    ultimas_ejecuciones: SyncEjecucion[];
    instancia?: BreakerEstado;
}

interface SaludResponse {
    status: string;
    instancia: string;
    azure_sql?: {
        estado: string;
        latencia_ms?: number;
        error?: string;
    };
    supabase?: {
        estado: string;
        hora?: string;
        resultados?: number;
        error?: string;
    };
    breaker?: BreakerEstado;
}

@Component({
    selector: 'app-replicacion',
    standalone: true,
    imports: [CampoDirective, FormsModule, MatIconModule, DecimalPipe],
    templateUrl: './replicacion.html',
    styleUrl: './replicacion.scss',
})
export class Replicacion {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
    private readonly http = inject(HttpClient);
    private readonly api = inject(ApiService);
    private readonly auth = inject(AuthService);
    private readonly router = inject(Router);
    private readonly documento = inject(DOCUMENT);
    private readonly destroyRef = inject(DestroyRef);

    private readonly intervaloMs = 15_000;
    private readonly recargar$ = new Subject<void>();
    private detenido = false;

    protected readonly rep = signal<ReplicacionResponse | null>(null);
    protected readonly salud = signal<SaludResponse | null>(null);
    protected readonly cargandoInicial = signal(true);
    protected readonly sinConexion = signal(false);
    protected readonly sinPermiso = signal(false);
    protected readonly error = signal('');
    protected readonly operando = signal<'generar' | 'expirar' | null>(null);
    protected readonly errorFechas = signal('');

    protected readonly esqueletos = [1, 2, 3, 4];
    protected readonly fh = fechaHora;

    protected desde = hoyIso();
    protected hasta = new Date(Date.now() + 30 * 864e5).toLocaleDateString('en-CA');

    protected readonly destinos = computed(() => {
        const lista = this.rep()?.resumen ?? [];
        return lista.map((item) => {
            const sincronizados = Number(item.sincronizados ?? 0);
            const pendientes = Number(item.pendientes ?? 0);
            const conError = Number(item.con_error ?? 0);
            const fallidos = Number(item.fallidos ?? 0);
            const total = sincronizados + pendientes + conError + fallidos;
            const porcentaje = total > 0 ? Math.min(100, (sincronizados / total) * 100) : 0;

            return {
                destino: item.destino,
                sincronizados,
                pendientes,
                conError,
                fallidos,
                total,
                porcentaje,
                ultimaSincronizacion: item.ultima_sincronizacion,
                lagTexto:
                    item.lag_promedio_ms !== null && item.lag_promedio_ms !== undefined
                        ? `${(Number(item.lag_promedio_ms) / 1000).toFixed(1)} s`
                        : '—',
            };
        });
    });

    protected readonly ejecuciones = computed(
        () => this.rep()?.ultimas_ejecuciones ?? [],
    );

    protected readonly resumenOutbox = computed(() => {
        const filas = this.destinos();
        const sincronizados = filas.reduce((acc, f) => acc + f.sincronizados, 0);
        const pendientes = filas.reduce((acc, f) => acc + f.pendientes, 0);
        const conError = filas.reduce((acc, f) => acc + f.conError, 0);
        const fallidos = filas.reduce((acc, f) => acc + f.fallidos, 0);
        const incidencias = pendientes + conError + fallidos;

        let tono: 'verde' | 'ambar' | 'rojo' = 'verde';
        let detalle = 'Sincronización al día';

        if (fallidos > 0 || conError > 0) {
            tono = 'rojo';
            detalle = `${conError} con error · ${fallidos} fallidos`;
        } else if (pendientes > 0) {
            tono = 'ambar';
            detalle = `${pendientes} eventos pendientes`;
        }

        return {
            sincronizados,
            pendientes,
            conError,
            fallidos,
            incidencias,
            tono,
            detalle,
        };
    });

    protected readonly modoApi = computed(() => {
        const s = this.salud();
        const r = this.rep();
        return s?.breaker?.modo ?? r?.instancia?.modo ?? '—';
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
                    const visible = this.documento.visibilityState === 'visible';
                    const conectado = ventana.navigator.onLine;
                    this.sinConexion.set(!conectado);
                    return visible && conectado;
                }),
                distinctUntilChanged(),
                switchMap((activo) =>
                    activo
                        ? merge(timer(0, this.intervaloMs), this.recargar$).pipe(
                            exhaustMap(() =>
                                this.detenido ? EMPTY : this.consultar(),
                            ),
                        )
                        : EMPTY,
                ),
                takeUntilDestroyed(this.destroyRef),
            )
            .subscribe();
    }

    protected limpiarErrorFechas() {
        if (this.errorFechas()) {
            this.errorFechas.set('');
        }
    }

    protected async generar() {
        if (this.operando() || !this.validarFechas()) {
            return;
        }

        this.operando.set('generar');
        try {
            const ok = await this.api.ejecutar(async () => {
                const r = await this.api.post('/api/citas/franjas/generar', {
                    desde: this.desde,
                    hasta: this.hasta,
                });
                this.api.ok(`Franjas creadas: ${r['franjas_creadas']}`);
            });
            if (ok) {
                this.recargar$.next();
            }
        } finally {
            this.operando.set(null);
        }
    }

    protected async expirar() {
        if (this.operando()) {
            return;
        }

        this.operando.set('expirar');
        try {
            const ok = await this.api.ejecutar(async () => {
                const r = await this.api.post('/api/pagos/expirar');
                this.api.ok(`Pagos expirados: ${r['pagos_expirados']}`);
            });
            if (ok) {
                this.recargar$.next();
            }
        } finally {
            this.operando.set(null);
        }
    }

    protected badgeClase(estado: string | null | undefined): string {
        const val = (estado ?? '').toUpperCase();
        if (val === 'UP' || val === 'OK' || val === 'AZURE') {
            return 'badge badge-verde';
        }
        if (val === 'DOWN' || val === 'ERROR' || val === 'FALLIDO') {
            return 'badge badge-rojo';
        }
        if (
            val === 'PARCIAL' ||
            val === 'CONTINGENCIA' ||
            val === 'NO_CONFIGURADA' ||
            val === 'PENDIENTE'
        ) {
            return 'badge badge-ambar';
        }
        return 'badge badge-azul';
    }

    protected rangoOutbox(e: SyncEjecucion): string {
        if (e.desde_outbox_id === null || e.hasta_outbox_id === null) {
            return '—';
        }
        return `${e.desde_outbox_id}–${e.hasta_outbox_id}`;
    }

    private validarFechas(): boolean {
        if (!validarCampos(this.campos)) return false;
        const rango = rangoFechas(this.desde, this.hasta, 120);
        if (rango) { this.errorFechas.set(rango); return false; }
        if (!this.desde || !this.hasta) {
            this.errorFechas.set('Selecciona tanto la fecha de inicio como la de fin.');
            return false;
        }
        if (this.desde > this.hasta) {
            this.errorFechas.set('La fecha "Desde" no puede ser posterior a "Hasta".');
            return false;
        }
        this.errorFechas.set('');
        return true;
    }

    private consultar(): Observable<unknown> {
        const salud$ = this.http
            .get<SaludResponse>(API_BASE + '/health/ready')
            .pipe(
                timeout(30_000),
                catchError((err: unknown) => {
                    if (
                        err instanceof HttpErrorResponse &&
                        err.status === 503 &&
                        err.error &&
                        typeof err.error === 'object'
                    ) {
                        return of(err.error as SaludResponse);
                    }
                    return of(null);
                }),
            );

        const replicacion$ = this.http
            .get<ReplicacionResponse>(API_BASE + '/api/admin/replicacion')
            .pipe(
                timeout(30_000),
                tap((datos) => {
                    this.rep.set(datos);
                    this.error.set('');
                }),
                catchError((err: unknown) => {
                    if (err instanceof HttpErrorResponse && err.status === 401) {
                        this.detenido = true;
                        this.auth.limpiar();
                        void this.router.navigate(['/login'], {
                            queryParams: { volver: '/admin/replicacion' },
                        });
                    } else if (err instanceof HttpErrorResponse && err.status === 403) {
                        this.detenido = true;
                        this.sinPermiso.set(true);
                        this.rep.set(null);
                        this.error.set(
                            'Tu cuenta no tiene permiso para consultar la replicación.',
                        );
                    } else {
                        this.error.set(
                            err instanceof HttpErrorResponse && err.status === 503
                                ? 'La base principal no está disponible para consultar el outbox.'
                                : 'No se pudo consultar el estado de replicación.',
                        );
                    }
                    return of(null);
                }),
            );

        return forkJoin({ salud: salud$, replicacion: replicacion$ }).pipe(
            tap(({ salud }) => {
                if (salud) {
                    this.salud.set(salud);
                }
                this.cargandoInicial.set(false);
            }),
        );
    }
}