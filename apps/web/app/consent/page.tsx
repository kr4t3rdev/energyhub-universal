"use client";

import { Suspense, useState } from "react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";

export default function ConsentPage() {
  return (
    <Suspense fallback={<main className="auth-page"><p role="status">Cargando autorización…</p></main>}>
      <ConsentContent />
    </Suspense>
  );
}

function ConsentContent() {
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string>();
  const searchParams = useSearchParams();
  const clientId = searchParams.get("client_id") ?? "cliente sin nombre";
  const scopes = (searchParams.get("scope") ?? "").split(" ").filter(Boolean);

  async function decide(accept: boolean) {
    setPending(true);
    setError(undefined);
    try {
      const response = await fetch("/api/better-auth/oauth2/consent", {
        method: "POST",
        credentials: "include",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          accept,
          oauth_query: window.location.search.slice(1),
        }),
      });
      if (!response.ok) {
        setError("No se pudo completar la autorización. Vuelve a iniciar el proceso.");
        return;
      }
      const result: { redirect?: boolean; url?: string } = await response.json();
      if (!result.redirect || !result.url) {
        setError("El proveedor devolvió una respuesta de autorización no válida.");
        return;
      }
      window.location.assign(result.url);
    } catch {
      setError("No se pudo conectar. Inténtalo de nuevo.");
    } finally {
      setPending(false);
    }
  }

  return (
    <main className="auth-page">
      <section className="auth-card" aria-labelledby="consent-title">
        <Link className="brand" href="/">
          <span className="brand-mark" aria-hidden="true">E<span>↗</span></span>
          <span>energyhub<small>UNIVERSAL</small></span>
        </Link>
        <p className="eyebrow muted">AUTORIZACIÓN</p>
        <h1 id="consent-title">¿Permitir acceso?</h1>
        <p className="auth-description"><strong>{clientId}</strong> solicita estos permisos:</p>
        <ul className="scope-list">
          {scopes.length ? scopes.map((scope) => <li key={scope}>{scope}</li>) : <li>Acceder a tu cuenta</li>}
        </ul>
        {error && <p className="auth-error" role="alert">{error}</p>}
        <div className="consent-actions">
          <button className="auth-submit" disabled={pending} onClick={() => void decide(true)} type="button">
            Permitir
          </button>
          <button className="auth-deny" disabled={pending} onClick={() => void decide(false)} type="button">
            Rechazar
          </button>
        </div>
        <p className="auth-footnote">Puedes rechazar y volver a la app sin conceder acceso.</p>
      </section>
    </main>
  );
}
