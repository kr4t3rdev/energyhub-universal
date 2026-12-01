"use client";

import { FormEvent, useState } from "react";
import Link from "next/link";

export default function SignInPage() {
  const [error, setError] = useState<string>();
  const [pending, setPending] = useState(false);

  async function signIn(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(undefined);
    setPending(true);

    const form = new FormData(event.currentTarget);
    try {
      const response = await fetch("/api/better-auth/sign-in/email", {
        method: "POST",
        credentials: "include",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: form.get("email"),
          password: form.get("password"),
          callbackURL: "/",
        }),
      });
      if (!response.ok) {
        setError("No se pudo iniciar sesión. Revisa tus datos e inténtalo de nuevo.");
        return;
      }
      const query = window.location.search;
      window.location.assign(query ? `/api/better-auth/oauth2/authorize${query}` : "/");
    } catch {
      setError("No se pudo conectar. Inténtalo de nuevo.");
    } finally {
      setPending(false);
    }
  }

  return (
    <main className="auth-page">
      <section className="auth-card" aria-labelledby="sign-in-title">
        <Link className="brand" href="/">
          <span className="brand-mark" aria-hidden="true">E<span>↗</span></span>
          <span>energyhub<small>UNIVERSAL</small></span>
        </Link>
        <p className="eyebrow muted">PILOTO DE ACCESO</p>
        <h1 id="sign-in-title">Iniciar sesión</h1>
        <p className="auth-description">Usa la cuenta de prueba habilitada para este piloto.</p>
        <form className="auth-form" onSubmit={signIn}>
          <label htmlFor="email">Correo electrónico</label>
          <input autoComplete="username" id="email" name="email" type="email" required />
          <label htmlFor="password">Contraseña</label>
          <input autoComplete="current-password" id="password" name="password" type="password" required />
          {error && <p className="auth-error" role="alert">{error}</p>}
          <button className="auth-submit" disabled={pending} type="submit">
            {pending ? "Conectando…" : "Continuar"}
          </button>
        </form>
        <p className="auth-footnote">El registro público está desactivado.</p>
      </section>
    </main>
  );
}
