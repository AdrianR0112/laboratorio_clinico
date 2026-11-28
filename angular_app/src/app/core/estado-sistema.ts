import { Injectable, signal } from '@angular/core';

/** Estado global: si la API está respondiendo desde la base de contingencia. */
@Injectable({ providedIn: 'root' })
export class EstadoSistema {
  readonly contingencia = signal(false);
}
