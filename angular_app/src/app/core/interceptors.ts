import { HttpErrorResponse, HttpEvent, HttpInterceptorFn, HttpResponse } from '@angular/common/http';
import { inject } from '@angular/core';
import { catchError, from, switchMap, tap, throwError } from 'rxjs';
import { AuthService } from './auth.service';
import { EstadoSistema } from './estado-sistema';

/** Añade el JWT, renueva el token ante un 401 y detecta el modo contingencia (X-Data-Source: supabase). */
export const authInterceptor: HttpInterceptorFn = (req, next) => {
  const auth = inject(AuthService);
  const estado = inject(EstadoSistema);
  const conToken = (t: string | null) =>
    t && !req.headers.has('Authorization') ? req.clone({ setHeaders: { Authorization: `Bearer ${t}` } }) : req;

  const marcar = tap((ev: HttpEvent<unknown>) => {
    if (ev instanceof HttpResponse) estado.contingencia.set(ev.headers.get('X-Data-Source') === 'supabase');
  });

  return next(conToken(auth.accessToken)).pipe(
    marcar,
    catchError((err: HttpErrorResponse) => {
      if (err.status === 401 && auth.autenticado() && !req.url.includes('/api/auth/')) {
        return from(auth.refrescar()).pipe(
          switchMap(ok => {
            if (!ok) { auth.limpiar(); return throwError(() => err); }
            return next(req.clone({ setHeaders: { Authorization: `Bearer ${auth.accessToken}` } })).pipe(marcar);
          }),
        );
      }
      if (err.status === 503) estado.contingencia.set(true);
      return throwError(() => err);
    }),
  );
};
