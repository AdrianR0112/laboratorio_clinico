import { QueryList, ViewChildren } from '@angular/core';
import { CampoDirective, validarCampos } from '../shared/campo.directive';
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
import { Pagina } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { API_BASE } from '../core/config';
import { fechaHora } from '../shared/formato';

type TabAuditoria = 0 | 1 | 2;

interface CambioAuditoria {
    id: number;
    tabla: string;
    registro_id: number;
    accion: 'I' | 'U' | 'D' | string;
    usuario_app: string | null;
    usuario_email: string | null;
    nombre_persona: string | null;
    cuentas_persona: number | null;
    otras_cuentas: string | null;
    instancia_api: string | null;
    valores_antes: string | Record<string, unknown> | null;
    valores_despues: string | Record<string, unknown> | null;
    created_at: string;
}

interface LogEvento {
    id: number;
    nivel: 'DEBUG' | 'INFO' | 'WARNING' | 'ERROR' | 'CRITICAL' | string;
    origen: string;
    endpoint: string | null;
    metodo_http: string | null;
    status_code: number | null;
    duracion_ms: number | null;
    mensaje: string;
    created_at: string;
}

interface AccesoAuditoria {
    id: number;
    email: string;
    exito: boolean | number;
    motivo: string | null;
    ip: string | null;
    created_at: string;
}

export interface CambioCampo {
    campo: string;
    antes: string;
    despues: string;
}

const TABS: readonly { id: TabAuditoria; etiqueta: string; icono: string }[] = [
    { id: 0, etiqueta: 'Cambios en datos', icono: 'dataset' },
    { id: 1, etiqueta: 'Eventos y errores', icono: 'terminal' },
    { id: 2, etiqueta: 'Accesos', icono: 'verified_user' },
];

const NIVELES = ['DEBUG', 'INFO', 'WARNING', 'ERROR', 'CRITICAL'] as const;

@Component({
    selector: 'app-auditoria',
    standalone: true,
    imports: [CampoDirective, FormsModule, MatIconModule, DecimalPipe],
    templateUrl: './auditoria.html',
    styleUrl: './auditoria.scss',
})
export class Auditoria {
  @ViewChildren(CampoDirective) protected campos?: QueryList<CampoDirective>;
    private readonly http = inject(HttpClient);
    private readonly auth = inject(AuthService);
    private readonly router = inject(Router);
    private readonly documento = inject(DOCUMENT);
    private readonly destroyRef = inject(DestroyRef);

    private readonly intervaloMs = 15_000;
    private readonly recargar$ = new Subject<void>();
    private detenido = false;

    protected readonly tabs = TABS;
    protected readonly niveles = NIVELES;
    protected readonly tab = signal<TabAuditoria>(0);

    // Filtros de Cambios en datos
    protected tabla = '';
    protected registro: number | null = null;

    // Filtros de Eventos y errores
    protected nivel = '';
    protected origen = '';

    // Filtro local de Accesos
    protected readonly buscarAcceso = signal('');

    protected readonly cambios = signal<CambioAuditoria[]>([]);
    protected readonly logs = signal<LogEvento[]>([]);
    protected readonly accesos = signal<AccesoAuditoria[]>([]);
    protected readonly total = signal(0);

    protected readonly cargandoInicial = signal(true);
    protected readonly sinConexion = signal(false);
    protected readonly sinPermiso = signal(false);
    protected readonly error = signal('');

    protected readonly esqueletos = [1, 2, 3, 4];
    protected readonly fh = fechaHora;

    protected readonly accesosVisibles = computed(() => {
        const q = this.buscarAcceso().trim().toLowerCase();
        const lista = this.accesos();
        if (!q) {
            return lista;
        }

        return lista.filter(
            (a) =>
                a.email.toLowerCase().includes(q) ||
                (a.ip ?? '').toLowerCase().includes(q) ||
                (a.motivo ?? '').toLowerCase().includes(q),
        );
    });

    protected readonly cantidadVisible = computed(() => {
        const actual = this.tab();
        if (actual === 0) return this.cambios().length;
        if (actual === 1) return this.logs().length;
        return this.accesosVisibles().length;
    });

    protected readonly tarjetas = computed(() => {
        const actual = this.tab();

        if (actual === 0) {
            const lista = this.cambios();
            const inserciones = lista.filter((x) => x.accion === 'I').length;
            const actualizaciones = lista.filter((x) => x.accion === 'U').length;
            const eliminaciones = lista.filter((x) => x.accion === 'D').length;

            return [
                {
                    titulo: 'Total de cambios',
                    valor: this.total(),
                    detalle: 'Registros auditados en base',
                    icono: 'fact_check',
                    tono: 'azul',
                },
                {
                    titulo: 'Inserciones',
                    valor: inserciones,
                    detalle: 'Nuevos registros en la muestra',
                    icono: 'add_circle_outline',
                    tono: 'verde',
                },
                {
                    titulo: 'Actualizaciones',
                    valor: actualizaciones,
                    detalle: 'Modificaciones en la muestra',
                    icono: 'edit_note',
                    tono: 'turquesa',
                },
                {
                    titulo: 'Eliminaciones',
                    valor: eliminaciones,
                    detalle: 'Bajas en la muestra actual',
                    icono: 'delete_outline',
                    tono: eliminaciones > 0 ? 'rojo' : 'violeta',
                },
            ];
        }

        if (actual === 1) {
            const lista = this.logs();
            const informativos = lista.filter(
                (x) => x.nivel === 'INFO' || x.nivel === 'DEBUG',
            ).length;
            const advertencias = lista.filter((x) => x.nivel === 'WARNING').length;
            const errores = lista.filter(
                (x) => x.nivel === 'ERROR' || x.nivel === 'CRITICAL',
            ).length;

            return [
                {
                    titulo: 'Total de eventos',
                    valor: this.total(),
                    detalle: 'Registros del filtro actual',
                    icono: 'terminal',
                    tono: 'azul',
                },
                {
                    titulo: 'Informativos',
                    valor: informativos,
                    detalle: 'Eventos INFO y DEBUG',
                    icono: 'info',
                    tono: 'turquesa',
                },
                {
                    titulo: 'Advertencias',
                    valor: advertencias,
                    detalle: 'Eventos WARNING en la muestra',
                    icono: 'warning_amber',
                    tono: advertencias > 0 ? 'ambar' : 'verde',
                },
                {
                    titulo: 'Errores y críticos',
                    valor: errores,
                    detalle: 'Eventos ERROR o CRITICAL',
                    icono: 'error_outline',
                    tono: errores > 0 ? 'rojo' : 'violeta',
                },
            ];
        }

        const lista = this.accesos();
        const exitosos = lista.filter((x) => Boolean(x.exito)).length;
        const fallidos = lista.filter((x) => !x.exito).length;
        const correosUnicos = new Set(lista.map((x) => x.email.toLowerCase())).size;

        return [
            {
                titulo: 'Total de accesos',
                valor: this.total(),
                detalle: 'Intentos de inicio de sesión',
                icono: 'login',
                tono: 'azul',
            },
            {
                titulo: 'Exitosos',
                valor: exitosos,
                detalle: 'Ingresos válidos en la muestra',
                icono: 'check_circle_outline',
                tono: 'verde',
            },
            {
                titulo: 'Fallidos',
                valor: fallidos,
                detalle: 'Intentos rechazados en la muestra',
                icono: 'gpp_bad',
                tono: fallidos > 0 ? 'rojo' : 'turquesa',
            },
            {
                titulo: 'Cuentas distintas',
                valor: correosUnicos,
                detalle: 'Correos únicos en la muestra',
                icono: 'manage_accounts',
                tono: 'violeta',
            },
        ];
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

    protected cambiarTab(nuevo: TabAuditoria) {
        if (this.tab() === nuevo) {
            return;
        }
        this.tab.set(nuevo);
        this.error.set('');
        this.recargar$.next();
    }

    protected aplicarFiltros() {
        if (!validarCampos(this.campos)) return;
        this.recargar$.next();
    }

    protected limpiarFiltros() {
        if (this.tab() === 0) {
            this.tabla = '';
            this.registro = null;
        } else if (this.tab() === 1) {
            this.nivel = '';
            this.origen = '';
        } else {
            this.buscarAcceso.set('');
            return;
        }
        this.recargar$.next();
    }

    protected hayFiltrosActivos(): boolean {
        if (this.tab() === 0) {
            return Boolean(this.tabla.trim() || this.registro !== null);
        }
        if (this.tab() === 1) {
            return Boolean(this.nivel || this.origen.trim());
        }
        return Boolean(this.buscarAcceso().trim());
    }

    protected etiquetaAccion(accion: string): string {
        if (accion === 'I') return 'Inserción';
        if (accion === 'U') return 'Cambio';
        if (accion === 'D') return 'Eliminación';
        return accion;
    }

    protected badgeAccion(accion: string): string {
        if (accion === 'I') return 'badge badge-verde';
        if (accion === 'D') return 'badge badge-rojo';
        return 'badge badge-azul';
    }

    protected badgeNivel(nivel: string): string {
        const n = (nivel ?? '').toUpperCase();
        if (n === 'ERROR' || n === 'CRITICAL') return 'badge badge-rojo';
        if (n === 'WARNING') return 'badge badge-ambar';
        if (n === 'INFO') return 'badge badge-verde';
        return 'badge badge-azul';
    }

    protected badgeHttp(status: number | null): string {
        if (status === null || status === undefined) return 'badge badge-azul';
        if (status >= 500) return 'badge badge-rojo';
        if (status >= 400) return 'badge badge-ambar';
        return 'badge badge-verde';
    }

    protected resumenCambios(a: CambioAuditoria): CambioCampo[] {
        const antes = this.parsearJson(a.valores_antes);
        const despues = this.parsearJson(a.valores_despues);
        const claves = Object.keys({ ...antes, ...despues }).filter(
            (k) =>
                !['row_ver', 'updated_at'].includes(k) &&
                JSON.stringify(antes[k]) !== JSON.stringify(despues[k]),
        );

        return claves.slice(0, 6).map((k) => ({
            campo: k,
            antes: this.formatearValor(antes[k]),
            despues: this.formatearValor(despues[k]),
        }));
    }

    private parsearJson(
        valor: string | Record<string, unknown> | null,
    ): Record<string, unknown> {
        if (!valor) return {};
        if (typeof valor === 'object') return valor;
        try {
            const parsed = JSON.parse(valor);
            return parsed && typeof parsed === 'object' ? parsed : {};
        } catch {
            return {};
        }
    }

    private formatearValor(valor: unknown): string {
        if (valor === null || valor === undefined || valor === '') {
            return '∅';
        }
        if (typeof valor === 'object') {
            return JSON.stringify(valor);
        }
        return String(valor);
    }

    private consultar(): Observable<Pagina<unknown> | null> {
        if (!validarCampos(this.campos, false)) return EMPTY;
        if (this.nivel && !["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"].includes(this.nivel)) return EMPTY;
        const actual = this.tab();
        const ruta = ['/api/admin/auditoria', '/api/admin/logs', '/api/admin/accesos'][
            actual
        ];

        let params = new HttpParams().set('size', '100');
        if (actual === 0) {
            const tablaLimpia = this.tabla.trim();
            if (tablaLimpia) params = params.set('tabla', tablaLimpia);
            if (this.registro !== null && this.registro !== undefined) {
                params = params.set('registro_id', String(this.registro));
            }
        } else if (actual === 1) {
            if (this.nivel) params = params.set('nivel', this.nivel);
            const origenLimpio = this.origen.trim();
            if (origenLimpio) params = params.set('origen', origenLimpio);
        }

        return this.http
            .get<Pagina<unknown>>(API_BASE + ruta, { params })
            .pipe(
                timeout(30_000),
                tap((pagina) => {
                    const lista = pagina.items ?? [];
                    if (actual === 0) {
                        this.cambios.set(lista as CambioAuditoria[]);
                    } else if (actual === 1) {
                        this.logs.set(lista as LogEvento[]);
                    } else {
                        this.accesos.set(lista as AccesoAuditoria[]);
                    }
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
                            queryParams: { volver: '/admin/auditoria' },
                        });
                    } else if (err instanceof HttpErrorResponse && err.status === 403) {
                        this.detenido = true;
                        this.sinPermiso.set(true);
                        this.cambios.set([]);
                        this.logs.set([]);
                        this.accesos.set([]);
                        this.total.set(0);
                        this.error.set(
                            'Tu cuenta no tiene permiso para consultar la auditoría.',
                        );
                    } else {
                        this.error.set(
                            err instanceof HttpErrorResponse && err.status === 503
                                ? 'La base principal no está disponible para consultar los registros.'
                                : 'No se pudo consultar los registros de auditoría.',
                        );
                    }

                    return of(null);
                }),
            );
    }
}