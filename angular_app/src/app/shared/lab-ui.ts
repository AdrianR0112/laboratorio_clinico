import { Component, input, output } from '@angular/core';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';

@Component({
  selector: 'lab-avisos',
  imports: [MatIconModule, MatProgressBarModule],
  template: '@if (cargando()) { <mat-progress-bar mode="indeterminate" aria-label="Cargando información" /> } @if (error()) { <div role="alert"><mat-icon aria-hidden="true">error_outline</mat-icon><span>{{ error() }}</span></div> }',
  styles: ':host{display:contents}div{display:flex;align-items:center;gap:10px;padding:14px 18px;border:1px solid #f2cdd1;border-radius:12px;background:#fff3f4;color:#a62535;font-size:13px;line-height:1.5}mat-icon{flex-shrink:0}',
})
export class LabAvisos {
  readonly cargando = input(false);
  readonly error = input('');
}

@Component({
  selector: 'lab-vacio',
  imports: [MatIconModule],
  template: '<div><span><mat-icon aria-hidden="true">{{ icono() }}</mat-icon></span><h3>{{ titulo() }}</h3><p>{{ detalle() }}</p></div>',
  styles: 'div{text-align:center;padding:48px 20px;color:#18324b}span{display:inline-grid;place-items:center;width:64px;height:64px;border-radius:20px;background:#eef4fd;color:#3674c7}mat-icon{width:30px;height:30px;font-size:30px}h3{margin:18px 0 8px;font-size:18px;font-weight:600}p{margin:0 auto;max-width:450px;font-size:13px;color:#687b8e;line-height:1.6}',
})
export class LabVacio {
  readonly icono = input('task_alt');
  readonly titulo = input('Sin pendientes');
  readonly detalle = input('');
}

@Component({
  selector: 'lab-paginacion',
  imports: [MatIconModule],
  template: '<footer><span>{{ total() }} registros · Página {{ pagina() }} de {{ paginas() }}</span><nav aria-label="Páginas del listado"><button type="button" aria-label="Página anterior" [disabled]="bloqueado() || pagina() <= 1" (click)="cambiar.emit(pagina()-1)"><mat-icon aria-hidden="true">chevron_left</mat-icon></button><button type="button" aria-label="Página siguiente" [disabled]="bloqueado() || pagina() >= paginas()" (click)="cambiar.emit(pagina()+1)"><mat-icon aria-hidden="true">chevron_right</mat-icon></button></nav></footer>',
  styles: 'footer{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:14px 20px;border-top:1px solid #e2e9f1;color:#687b8e;font-size:12px}nav{display:flex;gap:8px}button{display:grid;place-items:center;width:34px;height:34px;border:1px solid #dbe5f1;border-radius:9px;background:white;color:#175cd3;cursor:pointer}button:disabled{color:#a3afbc;background:#f6f8fa;cursor:default}button:focus-visible{outline:3px solid #a4c7fb;outline-offset:2px}',
})
export class LabPaginacion {
  readonly total = input(0);
  readonly pagina = input(1);
  readonly tamano = input(25);
  readonly bloqueado = input(false);
  readonly cambiar = output<number>();
  protected paginas(): number { return Math.max(1, Math.ceil(this.total() / this.tamano())); }
}

