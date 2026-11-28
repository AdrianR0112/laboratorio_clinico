import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { AuthService } from './auth.service';

export const autenticadoGuard: CanActivateFn = (_r, state) => {
  const auth = inject(AuthService);
  return auth.autenticado() ? true : inject(Router).createUrlTree(['/login'], { queryParams: { volver: state.url } });
};

/** Permite el acceso solo a los roles indicados; si no, redirige al inicio de su rol. */
export const rolGuard = (...roles: string[]): CanActivateFn => () => {
  const auth = inject(AuthService);
  const rol = auth.rol();
  return rol && roles.includes(rol) ? true : inject(Router).parseUrl(auth.rutaInicio());
};
