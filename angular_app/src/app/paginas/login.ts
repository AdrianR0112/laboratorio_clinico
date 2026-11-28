import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { HttpErrorResponse } from '@angular/common/http';
import { AuthService } from '../core/auth.service';
import { NOMBRE_APP } from '../core/config';

@Component({
  imports: [FormsModule, MatCardModule, MatFormFieldModule, MatInputModule, MatButtonModule, MatIconModule, MatProgressSpinnerModule],
  template: `
    <div class="fondo">
      <mat-card class="tarjeta">
        <mat-card-content>
          <div class="cabecera"><mat-icon class="logo">biotech</mat-icon>
            <h1>{{ nombre }}</h1><p>Laboratoristas · Médicos · Administradores</p></div>
          <form (ngSubmit)="ingresar()">
            <mat-form-field class="full"><mat-label>Correo electrónico</mat-label>
              <input matInput type="email" name="email" [(ngModel)]="email" required autocomplete="username"></mat-form-field>
            <mat-form-field class="full"><mat-label>Contraseña</mat-label>
              <input matInput type="password" name="password" [(ngModel)]="password" required autocomplete="current-password"></mat-form-field>
            @if (error()) { <p class="error">{{ error() }}</p> }
            <button mat-flat-button class="full" [disabled]="cargando() || !email || !password">
              @if (cargando()) { <mat-spinner diameter="20" /> } @else { Ingresar }
            </button>
          </form>
        </mat-card-content>
      </mat-card>
    </div>`,
  styles: `
    .fondo { min-height: 100vh; display: grid; place-items: center; background: var(--mat-sys-surface-container-low); }
    .tarjeta { width: 400px; max-width: 92vw; padding: 12px; }
    .cabecera { text-align: center; margin-bottom: 16px; } .logo { font-size: 44px; width: 44px; height: 44px; }
    h1 { font-size: 20px; margin: 8px 0 4px; } p { margin: 0; color: var(--mat-sys-on-surface-variant); }
    .full { width: 100%; } .error { color: var(--mat-sys-error); }`,
})
export class Login {
  private auth = inject(AuthService);
  private router = inject(Router);
  private route = inject(ActivatedRoute);
  protected nombre = NOMBRE_APP;
  protected email = '';
  protected password = '';
  protected cargando = signal(false);
  protected error = signal('');

  async ingresar() {
    this.cargando.set(true);
    this.error.set('');
    try {
      await this.auth.login(this.email.trim(), this.password);
      const volver = this.route.snapshot.queryParamMap.get('volver');
      await this.router.navigateByUrl(volver && volver !== '/' ? volver : this.auth.rutaInicio());
    } catch (e) {
      const d = e instanceof HttpErrorResponse ? e.error : null;
      this.error.set(d?.mensaje ?? 'No se pudo conectar con la API.');
    } finally {
      this.cargando.set(false);
    }
  }
}

@Component({
  imports: [MatButtonModule],
  template: `
    <div class="fondo"><div>
      <h2>Acceso no disponible</h2>
      <p>Este sistema es para laboratoristas, médicos y administradores.<br>Los pacientes usan el portal (Flutter).</p>
      <button mat-flat-button (click)="auth.logout()">Cerrar sesión</button>
    </div></div>`,
  styles: `.fondo { min-height: 100vh; display: grid; place-items: center; text-align: center; }`,
})
export class SinAcceso { protected auth = inject(AuthService); }
