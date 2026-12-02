import { DOCUMENT } from '@angular/common';
import { DestroyRef, WritableSignal, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { HttpClient, HttpErrorResponse, HttpParameterCodec, HttpParams } from '@angular/common/http';
import { Router } from '@angular/router';
import {
  BehaviorSubject, EMPTY, Observable, catchError, defer, distinctUntilChanged,
  expand, finalize, fromEvent, map, merge, of, reduce, startWith, tap, timeout,
} from 'rxjs';
import { AuthService } from '../core/auth.service';
import { API_BASE } from '../core/config';
import { Json, Pagina } from '../core/api.service';
import { sondear } from './sondeo';

/**
 * El codificador por defecto de Angular deja '+' sin codificar y el servidor lo lee como espacio
 * (p. ej. el grupo sanguíneo «O+»). Este codifica todos los caracteres reservados.
 */
const CODIFICADOR: HttpParameterCodec = {
  encodeKey: k => encodeURIComponent(k),
  encodeValue: v => encodeURIComponent(v),
  decodeKey: k => decodeURIComponent(k),
  decodeValue: v => decodeURIComponent(v),
};

export function parametros(q: Json = {}): HttpParams {
  let p = new HttpParams({ encoder: CODIFICADOR });
  for (const [k, v] of Object.entries(q)) {
    if (v !== '' && v !== null && v !== undefined) p = p.set(k, String(v));
  }
  return p;
}
export function paginaVacia(): Pagina { return { items: [], total: 0, page: 1, size: 25 }; }

/** Lee las páginas necesarias; no limita agenda/pagos a los primeros 100 registros. */
export function todas(http: HttpClient, ruta: string, q: Json, clave: string): Observable<Json[]> {
  const leer = (page: number) => http.get<Pagina>(API_BASE + ruta, {
    params: parametros({ ...q, page, size: 100 }),
  });
  return leer(1).pipe(
    expand(p => p.items.length && p.page * p.size < p.total ? leer(p.page + 1) : EMPTY),
    reduce((lista, p) => lista.concat(p.items), [] as Json[]),
    map(xs => [...new Map(xs.map(x => [x[clave], x])).values()]),
  );
}

/** Instanciar dentro del contexto de inyección de un componente. Solo repite GET. */
export class ConsultaAuto<T, Q> {
  private readonly documento = inject(DOCUMENT);
  private readonly destroyRef = inject(DestroyRef);
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly consulta$: BehaviorSubject<Q | null>;
  private readonly pausa$ = new BehaviorSubject(false);
  private pausas = 0;
  private detenido = false;
  readonly datos: WritableSignal<T>;
  readonly inicial = signal(true);
  readonly consultando = signal(false);
  readonly error = signal('');
  readonly listo = signal(false);

  constructor(
    private readonly vacio: T,
    q: Q | null,
    leer: (consulta: Q) => Observable<T>,
    private readonly alRecibir?: (datos: T) => void,
    intervalo = 15_000,
  ) {
    this.datos = signal<T>(vacio);
    this.consulta$ = new BehaviorSubject(q);
    this.inicial.set(q !== null);
    const ventana = this.documento.defaultView;
    const disponible$ = ventana ? merge(
      fromEvent(this.documento, 'visibilitychange'),
      fromEvent(ventana, 'online'), fromEvent(ventana, 'offline'),
    ).pipe(
      startWith(null),
      map(() => {
        if (!ventana.navigator.onLine) this.error.set('No hay conexión. Los datos pueden estar desactualizados.');
        return this.documento.visibilityState === 'visible' && ventana.navigator.onLine;
      }),
      distinctUntilChanged(),
    ) : of(false);

    sondear(this.consulta$, disponible$, this.pausa$, qActual => defer(() => {
      if (this.detenido) return EMPTY;
      this.consultando.set(true);
      this.inicial.set(!this.listo());
      return leer(qActual).pipe(
        timeout(30_000),
        tap(datos => {
          this.datos.set(datos);
          this.listo.set(true);
          this.error.set('');
          this.alRecibir?.(datos);
        }),
        catchError((e: unknown) => {
          const status = e instanceof HttpErrorResponse ? e.status : 0;
          if (status === 401 || status === 403) {
            this.detenido = true;
            this.datos.set(this.vacio);
            this.listo.set(false);
            this.error.set(status === 403 ? 'Tu cuenta no tiene permiso para consultar esta información.' : 'Tu sesión ha finalizado.');
            if (status === 401) {
              this.auth.limpiar();
              void this.router.navigate(['/login'], { queryParams: { volver: this.router.url } });
            }
          } else {
            this.error.set(status === 503
              ? 'El servicio no está disponible. Los datos pueden estar desactualizados.'
              : 'No se pudo consultar la información. Se intentará nuevamente.');
          }
          return EMPTY;
        }),
        finalize(() => {
          this.consultando.set(false);
          this.inicial.set(false);
        }),
      );
    }), intervalo).pipe(takeUntilDestroyed(this.destroyRef)).subscribe();
  }

  cambiar(q: Q | null, limpiar = true): void {
    if (this.destroyRef.destroyed || this.detenido) return;
    if (limpiar) {
      this.datos.set(this.vacio);
      this.listo.set(false);
    }
    this.error.set('');
    this.consulta$.next(q); // switchMap cancela la solicitud anterior.
    this.inicial.set(q !== null && !this.listo());
  }
  /** Cambios locales confirmados: una nueva lectura, sin botón visible. */
  actualizar(): void { this.cambiar(this.consulta$.value, false); }

  pausar(): () => void {
    this.pausas++;
    this.pausa$.next(true);
    let liberado = false;
    return () => {
      if (liberado) return;
      liberado = true;
      this.pausas = Math.max(0, this.pausas - 1);
      if (!this.destroyRef.destroyed && this.pausas === 0) this.pausa$.next(false);
    };
  }
}

