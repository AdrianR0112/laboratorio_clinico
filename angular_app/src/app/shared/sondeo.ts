import { Observable, EMPTY, combineLatest, exhaustMap, switchMap, timer } from 'rxjs';

/** Un cambio de filtro cancela la consulta antigua. Un tick nunca solapa otra lectura. */
export function sondear<Q, T>(
  consultas: Observable<Q | null>,
  disponible: Observable<boolean>,
  pausado: Observable<boolean>,
  leer: (consulta: Q) => Observable<T>,
  intervalo = 15_000,
): Observable<T> {
  return combineLatest([consultas, disponible, pausado]).pipe(
    switchMap(([q, visible, pausa]) =>
      q === null || !visible || pausa ? EMPTY :
        timer(0, intervalo).pipe(exhaustMap(() => leer(q))),
    ),
  );
}

