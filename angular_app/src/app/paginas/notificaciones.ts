import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective } from '../shared/campo.directive';
import { DecimalPipe, DOCUMENT } from '@angular/common';
import {
    HttpClient,
    HttpErrorResponse,
    HttpParams,
} from '@angular/common/http';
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
import { Router } from '@angular/router';
import {
    EMPTY,
    Observable,
    Subject,
    catchError,
    distinctUntilChanged,
    exhaustMap,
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
import { ApiService, Pagina } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { API_BASE } from '../core/config';
import { fechaHora } from '../shared/formato';

type FiltroEstado = '' | 'PENDIENTE' | 'ENVIADA' | 'FALLIDA';

interface NotificacionItem {
    id: number;
    email_destino: string;
    plantilla: string;
    estado: 'PENDIENTE' | 'ENVIANDO' | 'ENVIADA' | 'FALLIDA' | string;
    intentos: number;
    proveedor: string | null;
    proveedor_message_id: string | null;
    ultimo_error: string | null;
    entidad: string | null;
    entidad_id: number | null;
    programada_en: string | null;
    enviada_en: string | null;
    created_at: string | null;
}

const FILTROS: readonly { valor: FiltroEstado; etiqueta: string }[] = [
    { valor: '', etiqueta: 'Todas' },
    { valor: 'PENDIENTE', etiqueta: 'Pendientes' },
    { valor: 'ENVIADA', etiqueta: 'Enviadas' },
    { valor: 'FALLIDA', etiqueta: 'Fallidas' },
];

@Component({
    selector: 'app-notificaciones',
    standalone: true,
    imports: [CampoDirective, FormsModule, MatIconModule, DecimalPipe],
    templateUrl: './notificaciones.html',
    styleUrl: './notificaciones.scss',
})
export class Notificaciones {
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

    protected readonly filtros = FILTROS;
    protected readonly estado = signal<FiltroEstado>('');
    protected readonly busqueda = signal('');

    protected readonly items = signal<NotificacionItem[]>([]);
    protected readonly total = signal(0);
    protected readonly cargandoInicial = signal(true);
    protected readonly procesando = signal(false);
    protected readonly sinConexion = signal(false);
    protected readonly sinPermiso = signal(false);
    protected readonly error = signal('');

    protected readonly esqueletos = [1, 2, 3, 4];
    protected readonly fh = fechaHora;

    protected readonly visibles = computed(() => {
        const q = this.busqueda().trim().toLowerCase();
        const lista = this.items();
        if (!q) {
            return lista;
        }

        return lista.filter((n) => {
            const entidad = `${n.entidad ?? ''} ${n.entidad_id ?? ''}`.toLowerCase();
            return (
                n.email_destino.toLowerCase().includes(q) ||
                n.plantilla.toLowerCase().includes(q) ||
                entidad.includes(q) ||
                String(n.id).includes(q)
            );
        });
    });

    protected readonly resumen = computed(() => {
        const lista = this.items();
        let pendientes = 0;
        let enviadas = 0;
        let fallidas = 0;

        for (const n of lista) {
            if (n.estado === 'PENDIENTE' || n.estado === 'ENVIANDO') {
                pendientes += 1;
            } else if (n.estado === 'ENVIADA') {
                enviadas += 1;
            } else if (n.estado === 'FALLIDA') {
                fallidas += 1;
            }
        }

        return {
            total: this.total(),
            pendientes,
            enviadas,
            fallidas,
        };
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
                        ? this.recargar$.pipe(
                            startWith(undefined),
                            switchMap(() =>
                                timer(0, this.intervaloMs).pipe(
                                    exhaustMap(() =>
                                        this.detenido ? EMPTY : this.consultar(),
                                    ),
                                ),
                            ),
                        )
                        : EMPTY,
                ),
                takeUntilDestroyed(this.destroyRef),
            )
            .subscribe();
    }

    protected seleccionarEstado(nuevo: FiltroEstado) {
        if (this.estado() === nuevo) {
            return;
        }
        this.estado.set(nuevo);
        this.recargar$.next();
    }

    protected async procesar() {
        if (this.procesando()) {
            return;
        }

        this.procesando.set(true);
        try {
            const ok = await this.api.ejecutar(async () => {
                const r = await this.api.post('/api/notificaciones/procesar');
                this.api.ok(
                    `Procesadas ${r['procesadas']}: ${r['enviadas']} enviadas, ${r['fallidas']} fallidas`,
                );
            });
            if (ok) {
                this.recargar$.next();
            }
        } finally {
            this.procesando.set(false);
        }
    }

    protected badgeClase(estado: string | null | undefined): string {
        const val = (estado ?? '').toUpperCase();
        if (val === 'ENVIADA') {
            return 'badge badge-verde';
        }
        if (val === 'FALLIDA') {
            return 'badge badge-rojo';
        }
        if (val === 'PENDIENTE' || val === 'ENVIANDO') {
            return 'badge badge-ambar';
        }
        return 'badge badge-azul';
    }

    private consultar(): Observable<Pagina<NotificacionItem> | null> {
        let params = new HttpParams().set('size', '100');
        const filtro = this.estado();
        if (filtro) {
            params = params.set('estado', filtro);
        }

        return this.http
            .get<Pagina<NotificacionItem>>(API_BASE + '/api/notificaciones', {
                params,
            })
            .pipe(
                timeout(30_000),
                tap((pagina) => {
                    this.items.set(pagina.items ?? []);
                    this.total.set(Number(pagina.total ?? 0));
                    this.error.set('');
                    this.cargandoInicial.set(false);
                }),
                catchError((err: unknown) => {
                    this.cargandoInicial.set(false);

                    if (err instanceof HttpErrorResponse && err.status === 401) {
                        this.detenido = true;
                        this.auth.limpiar();
                        void this.router.navigate(['/login'], {
                            queryParams: { volver: '/admin/notificaciones' },
                        });
                    } else if (err instanceof HttpErrorResponse && err.status === 403) {
                        this.detenido = true;
                        this.sinPermiso.set(true);
                        this.items.set([]);
                        this.total.set(0);
                        this.error.set(
                            'Tu cuenta no tiene permiso para consultar las notificaciones.',
                        );
                    } else {
                        this.error.set(
                            err instanceof HttpErrorResponse && err.status === 503
                                ? 'La base principal no está disponible para consultar la cola.'
                                : 'No se pudo consultar la cola de notificaciones.',
                        );
                    }

                    return of(null);
                }),
            );
    }
}