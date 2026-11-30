import {
  AfterViewInit, Directive, ElementRef, HostListener, Input, OnChanges, OnDestroy,
  QueryList, Renderer2, forwardRef, inject,
} from '@angular/core';
import {
  AbstractControl, ControlValueAccessor, NG_VALIDATORS, NG_VALUE_ACCESSOR,
  ValidationErrors, Validator,
} from '@angular/forms';
import { ReglaCampo, TipoCampo, caracteres, validarValor } from './reglas-entrada';

let secuencia = 0;

/** Accesor único para ngModel: rechaza la edición completa, nunca recorta ni limpia secretos. */
@Directive({
  selector: 'input[appCampo],textarea[appCampo]',
  standalone: true,
  exportAs: 'campoValidado',
  providers: [
    { provide: NG_VALUE_ACCESSOR, useExisting: forwardRef(() => CampoDirective), multi: true },
    { provide: NG_VALIDATORS, useExisting: forwardRef(() => CampoDirective), multi: true },
  ],
})
export class CampoDirective implements ControlValueAccessor, Validator, AfterViewInit, OnChanges, OnDestroy {
  @Input() appCampo: TipoCampo = 'texto';
  @Input() campoMax = 100;
  @Input() campoMin = 0;
  @Input() campoRequerido = false;
  @Input() campoMultilinea = false;
  @Input() campoMinimo?: number;
  @Input() campoMaximo?: number;
  @Input() campoDecimales = 4;
  @Input() campoDesde = '';
  @Input() campoHasta = '';

  private el = inject<ElementRef<HTMLInputElement | HTMLTextAreaElement>>(ElementRef).nativeElement;
  private renderer = inject(Renderer2);
  private aceptado = '';
  private componiendo = false;
  private tocado = false;
  private aviso = '';
  private etiqueta?: HTMLElement;
  private readonly id = 'validacion-campo-' + (++secuencia);
  private cambiar: (v: unknown) => void = () => {};
  private tocar: () => void = () => {};
  private revalidar: () => void = () => {};

  private regla(): ReglaCampo {
    return {
      tipo: this.appCampo, max: this.campoMax, min: this.campoMin,
      requerido: this.campoRequerido, multilinea: this.campoMultilinea,
      minimo: this.campoMinimo, maximo: this.campoMaximo, decimales: this.campoDecimales,
      desde: this.campoDesde, hasta: this.campoHasta,
    };
  }

  ngAfterViewInit(): void {
    // Mantener el mensaje dentro de la misma celda evita crear otra columna en filas flex/grid.
    const contenedor = this.el.closest('mat-form-field') ?? this.el.closest('label') ?? this.el.parentElement;
    const etiqueta = this.renderer.createElement('small') as HTMLElement;
    this.etiqueta = etiqueta;
    this.renderer.setAttribute(etiqueta, 'id', this.id);
    this.renderer.setAttribute(etiqueta, 'role', 'status');
    this.renderer.setAttribute(etiqueta, 'aria-live', 'polite');
    this.renderer.setStyle(etiqueta, 'color', '#a62535');
    this.renderer.setStyle(etiqueta, 'font-size', '12px');
    this.renderer.setStyle(etiqueta, 'line-height', '1.4');
    this.renderer.setStyle(etiqueta, 'display', 'none');
    this.renderer.appendChild(contenedor, etiqueta);
    const ids = this.el.getAttribute('aria-describedby') ?? '';
    this.renderer.setAttribute(this.el, 'aria-describedby', (ids + ' ' + this.id).trim());
    this.dibujar();
  }

  ngOnChanges(): void { this.revalidar(); if (this.tocado) this.dibujar(); }
  ngOnDestroy(): void { if (this.etiqueta?.parentNode) this.renderer.removeChild(this.etiqueta.parentNode, this.etiqueta); }
  writeValue(valor: unknown): void {
    this.aceptado = valor === null || valor === undefined ? '' : String(valor);
    this.renderer.setProperty(this.el, 'value', this.aceptado);
    this.aviso = '';
    if (this.tocado) this.dibujar();
  }
  registerOnChange(fn: (v: unknown) => void): void { this.cambiar = fn; }
  registerOnTouched(fn: () => void): void { this.tocar = fn; }
  registerOnValidatorChange(fn: () => void): void { this.revalidar = fn; }
  setDisabledState(disabled: boolean): void { this.renderer.setProperty(this.el, 'disabled', disabled); }

  validate(control: AbstractControl): ValidationErrors | null {
    const error = this.aviso || validarValor(control.value, this.regla());
    return error ? { campo: { mensaje: error } } : null;
  }

  private propuesto(texto: string): string {
    const inicio = this.el.selectionStart ?? this.el.value.length;
    const fin = this.el.selectionEnd ?? inicio;
    return this.el.value.slice(0, inicio) + texto + this.el.value.slice(fin);
  }
  private rechazar(mensaje: string): void {
    this.aviso = mensaje;
    this.revalidar();
    this.dibujar();
  }

  @HostListener('beforeinput', ['$event'])
  antes(evento: Event): void {
    const e = evento as InputEvent;
    if (this.appCampo === 'fecha' || e.isComposing || !e.inputType.startsWith('insert') || e.data === null) return;
    const error = caracteres(this.propuesto(e.data), this.regla());
    if (error && e.cancelable) { e.preventDefault(); this.rechazar(error); }
  }
  @HostListener('paste', ['$event'])
  pegar(evento: Event): void {
    const e = evento as ClipboardEvent;
    if (!e.clipboardData || this.appCampo === 'fecha') return;
    const texto = e.clipboardData.getData('text').replace(/\r\n?/g, '\n');
    const error = caracteres(this.propuesto(texto), this.regla());
    if (error) { e.preventDefault(); this.rechazar(error); }
  }
  @HostListener('compositionstart')
  inicioComposicion(): void { this.componiendo = true; }
  @HostListener('compositionend')
  finComposicion(): void { this.componiendo = false; this.entrada(); }
  @HostListener('input')
  entrada(): void {
    if (this.componiendo) return;
    const v = this.el.value;
    const error = this.appCampo === 'fecha' ? '' : caracteres(v, this.regla());
    if (error) {
      this.renderer.setProperty(this.el, 'value', this.aceptado);
      this.rechazar(error);
      return;
    }
    this.aceptado = v;
    this.aviso = '';
    // Los decimales se conservan como texto hasta validar y construir el payload.
    // Los enteros mantienen los modelos number|null utilizados por la aplicación.
    this.cambiar(this.appCampo === 'entero' ? (v === '' ? null : Number(v)) : v);
    this.revalidar();
    this.dibujar();
  }
  @HostListener('change')
  cambio(): void { this.entrada(); }
  @HostListener('blur')
  salir(): void { this.tocado = true; this.tocar(); this.dibujar(); }

  errorActual(): string {
    if (this.el.disabled) return '';
    if (this.componiendo) return 'Termina de escribir antes de continuar.';
    if (this.el.validity.badInput) return 'Completa un valor válido.';
    return this.aviso || validarValor(this.el.value, this.regla());
  }
  comprobar(): boolean {
    // Incluye autocompletado que no haya emitido input.
    if (this.el.value !== this.aceptado) this.entrada();
    this.tocado = true;
    this.tocar();
    this.dibujar();
    return !this.errorActual();
  }
  enfocar(): void { this.el.focus(); }
  private dibujar(): void {
    const error = this.aviso || (this.tocado ? this.errorActual() : '');
    this.renderer.setAttribute(this.el, 'aria-invalid', error ? 'true' : 'false');
    if (this.etiqueta) {
      this.renderer.setProperty(this.etiqueta, 'textContent', error);
      this.renderer.setStyle(this.etiqueta, 'display', error ? 'block' : 'none');
    }
  }
}

/** El chequeo de submit es necesario: un botón click no ejecuta validación HTML por sí solo. */
export function validarCampos(campos?: QueryList<CampoDirective>, mostrar = true): boolean {
  if (!campos) return true; // Lecturas iniciales en constructor, antes de crear la vista.
  let primero: CampoDirective | undefined;
  for (const campo of campos) {
    const valido = mostrar ? campo.comprobar() : !campo.errorActual();
    if (!valido && !primero) primero = campo;
  }
  if (mostrar) primero?.enfocar();
  return !primero;
}

