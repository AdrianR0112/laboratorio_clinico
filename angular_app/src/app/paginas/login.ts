import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal } from '@angular/core';
import { ActivatedRoute, Router } from '@angular/router';
import { MatIconModule } from '@angular/material/icon';
import { MatButtonModule } from '@angular/material/button';

import { AuthService } from '../core/auth.service';

type Campo = 'correo' | 'clave';

// Política de caracteres para el correo.
// El formato completo se comprueba por separado.
const CARACTERES_CORREO = /^[A-Za-z0-9@._%+\-]*$/;

// ASCII visible: letras, números y signos.
// Excluye espacios, controles, emojis y caracteres invisibles.
const CARACTERES_CLAVE = /^[\x21-\x7E]*$/;

@Component({
  selector: 'app-login',
  standalone: true,
  imports: [MatIconModule],
  templateUrl: './login.html',
  styleUrl: './login.scss',
})
export class Login {
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly route = inject(ActivatedRoute);

  protected readonly maxCorreo = 150;
  protected readonly maxClave = 128;
  protected readonly minClave = 8;

  protected readonly correo = signal('');
  protected readonly clave = signal('');

  protected readonly correoTocado = signal(false);
  protected readonly claveTocada = signal(false);

  protected readonly avisoCorreo = signal('');
  protected readonly avisoClave = signal('');

  protected readonly mostrarClave = signal(false);
  protected readonly mayusculas = signal(false);
  protected readonly cargando = signal(false);
  protected readonly errorServidor = signal('');

  protected readonly errorCorreo = computed(() => {
    const valor = this.correo();

    if (!valor) {
      return 'Ingresa tu correo electrónico.';
    }

    if (valor.length > this.maxCorreo) {
      return `El correo admite hasta ${this.maxCorreo} caracteres.`;
    }

    if (!CARACTERES_CORREO.test(valor)) {
      return 'El correo contiene caracteres no permitidos.';
    }

    const partes = valor.split('@');

    if (partes.length !== 2) {
      return 'Ingresa un correo válido, por ejemplo: nombre@dominio.com.';
    }

    const [usuario, dominio] = partes;

    if (
      !usuario ||
      usuario.length > 64 ||
      usuario.startsWith('.') ||
      usuario.endsWith('.') ||
      usuario.includes('..')
    ) {
      return 'Revisa la parte del correo anterior al símbolo @.';
    }

    // Cada sección del dominio debe tener entre 1 y 63 caracteres.
    const secciones = dominio.split('.');
    const seccionValida =
      /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/;

    if (
      secciones.length < 2 ||
      secciones.some((seccion) => !seccionValida.test(seccion)) ||
      !/^[A-Za-z]{2,63}$/.test(secciones[secciones.length - 1])
    ) {
      return 'Ingresa un dominio válido, por ejemplo: bioandes.test.';
    }

    return '';
  });

  protected readonly errorClave = computed(() => {
    const valor = this.clave();

    if (!valor) {
      return 'Ingresa tu contraseña.';
    }

    if (valor.length < this.minClave) {
      return `La contraseña debe tener al menos ${this.minClave} caracteres.`;
    }

    if (valor.length > this.maxClave) {
      return `La contraseña admite hasta ${this.maxClave} caracteres.`;
    }

    if (!CARACTERES_CLAVE.test(valor)) {
      return 'No se permiten espacios, emojis ni caracteres fuera de ASCII.';
    }

    return '';
  });

  protected readonly mensajeCorreo = computed(() => {
    return (
      this.avisoCorreo() ||
      (this.correoTocado() ? this.errorCorreo() : '')
    );
  });

  protected readonly mensajeClave = computed(() => {
    return (
      this.avisoClave() ||
      (this.claveTocada() ? this.errorClave() : '')
    );
  });

  protected readonly puedeIngresar = computed(() => {
    return (
      !this.cargando() &&
      !this.errorCorreo() &&
      !this.errorClave() &&
      !this.avisoCorreo() &&
      !this.avisoClave()
    );
  });

  /**
   * Comprueba los caracteres y el límite de longitud.
   * Permite valores incompletos mientras la persona escribe.
   */
  private restriccion(valor: string, campo: Campo): string {
    const maximo = campo === 'correo' ? this.maxCorreo : this.maxClave;

    if (valor.length > maximo) {
      return `Se permiten como máximo ${maximo} caracteres.`;
    }

    const patron =
      campo === 'correo' ? CARACTERES_CORREO : CARACTERES_CLAVE;

    if (!patron.test(valor)) {
      return campo === 'correo'
        ? 'Usa letras, números y los signos @ . _ % + -. Sin espacios ni emojis.'
        : 'Usa letras sin tildes, números o símbolos. Sin espacios ni emojis.';
    }

    return '';
  }

  private establecerAviso(campo: Campo, mensaje: string): void {
    if (campo === 'correo') {
      this.avisoCorreo.set(mensaje);
    } else {
      this.avisoClave.set(mensaje);
    }
  }

  /**
   * Calcula cómo quedaría el campo al insertar o pegar texto.
   * Respeta la selección: si hay texto seleccionado, se reemplaza.
   */
  private valorPropuesto(
    input: HTMLInputElement,
    texto: string,
  ): string {
    const inicio = input.selectionStart ?? input.value.length;
    const fin = input.selectionEnd ?? inicio;

    return (
      input.value.slice(0, inicio) +
      texto +
      input.value.slice(fin)
    );
  }

  protected antesDeInsertar(evento: Event, campo: Campo): void {
    const eventoEntrada = evento as InputEvent;

    // La composición se comprueba al finalizar.
    if (
      eventoEntrada.isComposing ||
      !eventoEntrada.inputType.startsWith('insert') ||
      eventoEntrada.data === null
    ) {
      return;
    }

    const input = evento.target as HTMLInputElement;
    const siguiente = this.valorPropuesto(input, eventoEntrada.data);
    const mensaje = this.restriccion(siguiente, campo);

    if (mensaje && evento.cancelable) {
      evento.preventDefault();
      this.establecerAviso(campo, mensaje);
    }
  }

  protected alPegar(evento: ClipboardEvent, campo: Campo): void {
    if (!evento.clipboardData) {
      return;
    }

    const input = evento.target as HTMLInputElement;
    const texto = evento.clipboardData.getData('text');
    const siguiente = this.valorPropuesto(input, texto);
    const mensaje = this.restriccion(siguiente, campo);

    if (mensaje) {
      // Se rechaza el pegado completo. No se modifica la contraseña.
      evento.preventDefault();
      this.establecerAviso(campo, mensaje);
    }
  }

  protected actualizar(evento: Event, campo: Campo): void {
    if (evento instanceof InputEvent && evento.isComposing) {
      return;
    }

    this.recogerValor(evento.target as HTMLInputElement, campo);
  }

  /**
   * Respaldo para autocompletado, dictado y eventos no cancelables.
   * Si el valor es inválido, restaura el último valor aceptado.
   */
  private recogerValor(input: HTMLInputElement, campo: Campo): void {
    const valor = input.value;
    const mensaje = this.restriccion(valor, campo);

    if (mensaje) {
      input.value = campo === 'correo' ? this.correo() : this.clave();
      this.establecerAviso(campo, mensaje);
      return;
    }

    if (campo === 'correo') {
      this.correo.set(valor);
    } else {
      this.clave.set(valor);
    }

    this.establecerAviso(campo, '');
    this.errorServidor.set('');
  }

  protected marcarTocado(campo: Campo): void {
    if (campo === 'correo') {
      this.correoTocado.set(true);
    } else {
      this.claveTocada.set(true);
      this.mayusculas.set(false);
    }
  }

  protected comprobarMayusculas(evento: KeyboardEvent): void {
    this.mayusculas.set(evento.getModifierState('CapsLock'));
  }

  protected alternarClave(input: HTMLInputElement): void {
    this.mostrarClave.update((visible) => !visible);
    input.focus();
  }

  protected async ingresar(
    evento: Event,
    inputCorreo: HTMLInputElement,
    inputClave: HTMLInputElement,
  ): Promise<void> {
    evento.preventDefault();

    if (this.cargando()) {
      return;
    }

    // Lee también los valores reales por si un gestor de contraseñas
    // ha completado los campos sin emitir los eventos habituales.
    this.recogerValor(inputCorreo, 'correo');
    this.recogerValor(inputClave, 'clave');

    this.correoTocado.set(true);
    this.claveTocada.set(true);

    if (!this.puedeIngresar()) {
      if (this.errorCorreo() || this.avisoCorreo()) {
        inputCorreo.focus();
      } else {
        inputClave.focus();
      }
      return;
    }

    this.cargando.set(true);
    this.errorServidor.set('');

    try {
      // La contraseña se envía exactamente como se escribió.
      await this.auth.login(this.correo().toLowerCase(), this.clave());

      const volver = this.route.snapshot.queryParamMap.get('volver');

      // Solo admite destinos internos de las pantallas existentes.
      const destinoPermitido =
        /^\/(?:admin|laboratorio|medico|pacientes|resultados|tratamientos|solicitudes)(?:\/|[?#]|$)/;

      const destino =
        this.auth.rol() && volver && destinoPermitido.test(volver)
          ? volver
          : this.auth.rutaInicio();

      const navegacionCorrecta = await this.router.navigateByUrl(destino);

      if (!navegacionCorrecta) {
        this.errorServidor.set(
          'La sesión inició, pero no se pudo abrir la pantalla de destino.',
        );
      }
    } catch (error: unknown) {
      this.errorServidor.set(this.mensajeDeError(error));
    } finally {
      this.cargando.set(false);
    }
  }

  private mensajeDeError(error: unknown): string {
    if (!(error instanceof HttpErrorResponse)) {
      return 'No se pudo completar el inicio de sesión. Inténtalo nuevamente.';
    }

    switch (error.status) {
      case 0:
        return 'No se pudo conectar con el servicio. Revisa tu conexión e inténtalo nuevamente.';
      case 400:
      case 422:
        return 'Revisa el correo y la contraseña ingresados.';
      case 401:
        return 'El correo o la contraseña son incorrectos.';
      case 403:
        return 'Tu cuenta no tiene acceso. Contacta al administrador.';
      case 423:
        return 'La cuenta está bloqueada temporalmente. Inténtalo más tarde.';
      case 429:
        return 'Se realizaron demasiados intentos. Espera un momento.';
      case 503:
        return 'El servicio no está disponible temporalmente. Inténtalo más tarde.';
      default:
        return 'Ocurrió un error al iniciar sesión. Inténtalo nuevamente.';
    }
  }
}

/**
 * Se conserva esta clase porque app.routes.ts la importa
 * desde este mismo archivo.
 */
@Component({
  selector: 'app-sin-acceso',
  standalone: true,
  imports: [MatButtonModule, MatIconModule],
  template: `
    <main class="sin-acceso">
      <section>
        <mat-icon aria-hidden="true">lock_person</mat-icon>

        <h1>Acceso no disponible</h1>

        <p>
          Este sistema está dirigido a laboratoristas, médicos
          y administradores.
        </p>

        <p>Los pacientes deben utilizar el portal de pacientes.</p>

        <button mat-flat-button type="button" (click)="auth.logout()">
          Cerrar sesión
        </button>
      </section>
    </main>
  `,
  styles: `
    :host {
      display: block;
    }

    .sin-acceso {
      min-height: 100dvh;
      display: grid;
      place-items: center;
      padding: 24px;
      box-sizing: border-box;
      background: #f2f6fa;
    }

    section {
      width: min(100%, 440px);
      padding: 36px;
      box-sizing: border-box;
      background: white;
      border: 1px solid #e1e8ef;
      border-radius: 24px;
      text-align: center;
    }

    mat-icon {
      width: 48px;
      height: 48px;
      font-size: 48px;
      color: #175cd3;
    }

    h1 {
      color: #15324f;
      font-size: 26px;
    }

    p {
      color: #526579;
      line-height: 1.6;
    }

    button {
      margin-top: 16px;
    }
  `,
})
export class SinAcceso {
  protected readonly auth = inject(AuthService);
}