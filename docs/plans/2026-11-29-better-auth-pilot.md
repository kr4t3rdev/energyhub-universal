# Piloto local de Better Auth

Estado: en curso. Este documento registra la transición local y no autoriza
despliegues ni conexiones a Railway.

## Estado del entorno local

- Se generó el SQL con `better-auth/db/migration` de Better Auth 1.7.29 y se
  revisaron las 12 tablas y 18 índices. Se aplicó en una sola transacción a
  `energyhub_better_auth_local` en `127.0.0.1:5433`. Al comparar nuevamente con
  la configuración del piloto no quedaron cambios pendientes. El SQL generado
  está en `.local/better-auth-1.7.29.sql`.
- Se verificó en PostgreSQL el registro de `EnergyHub iOS local` como cliente
  nativo sin secreto, con PKCE obligatorio, vinculado a
  `https://api.energyhub.local` (RS256, 300 segundos).

## Verificación local completa — 2026-12-01

Con Better Auth en `127.0.0.1:3410` y la API Go en `127.0.0.1:8410/8411` con
`AUTH_PROVIDER=better-auth`:

- Membresía `owner` otorgada explícitamente al `sub` del piloto
  (`kCrt862dyqdbTqPnTPOtZPwBqWASa0Fi`) con `cmd/membership grant`; organización
  `energyhub-test` y sitio `Casa de prueba iOS` creados por el mismo CLI.
- `GET /v1/organizations` → 200 con `EnergyHub Pruebas` y rol `owner`.
- Sitios, resumen y dispositivos del sitio → 200.
- Sin token → 401; sitio de otra organización → 403.
- Access token renovado con `refresh_token` → 200; ID token → 401.
- `go test -race ./...` en verde.

## Entorno hospedado aislado — 2026-12-01

- PostgreSQL dedicada `energyhub-better-auth-pilot` (Neon, plan gratuito) con el
  mismo esquema: 30 sentencias aplicadas y 12 tablas verificadas; solo Preview.
- issuer HTTPS público en `https://energyhub-auth-pilot-web.vercel.app`
  (proyecto aislado `energyhub-auth-pilot-web`, con la autenticación de Vercel
  desactivada solo en ese proyecto). `GET /.well-known/openid-configuration` y
  `/jwks` responden 200; el issuer publicado incluye `/api/better-auth`.
- Cliente nativo público `02815ee9-dee5-4535-b9af-902d444fe0b7` con PKCE
  obligatorio y recurso `https://energyhub-auth-pilot-api.vercel.app`
  (RS256, 300 s), verificado en la base hospedada.
- Flujo hospedado real: login, consentimiento y canje con PKCE correctos. El
  token resultante es `at+jwt` RS256 de 300 s y lleva
  `iss`, `aud` del recurso API, `azp`, `client_id` y `scope`.
- Verificación criptográfica independiente contra el JWKS del issuer hospedado:
  firma RS256 válida, `kid` presente, issuer y audiencia coincidentes, y
  expiración con ~302 s restantes medida contra la fecha del propio issuer.

## Bloqueo conocido: reloj del Mac adelantado ~1 hora

- El reloj del Mac está unos 60 minutos por delante de la hora real. Los tokens del
  issuer hospedado se emiten con la hora correcta, así que `oidc` los registra
  como caducados y la API Go responde 401. No es un defecto del piloto.
- El usuario optó por no corregir la hora del sistema en esta sesión, de modo
  que la validación remota de extremo a extremo queda pendiente hasta
  sincronizar el reloj (`sudo sntp -sS time.apple.com`) o usar otro host.
- Evidencia recopilada: la criptografía, el issuer, la audiencia y la expiración
  del token hospedado son correctos; la ruta Go se verificó íntegra con el
  issuer local.

## Decisiones de seguridad

- Auth0 sigue disponible como proveedor seleccionado por `AUTH_PROVIDER=auth0`.
- Better Auth se selecciona explícitamente con `AUTH_PROVIDER=better-auth`;
  `BETTER_AUTH_ISSUER` y `BETTER_AUTH_AUDIENCE` no sustituyen ni renombran
  `AUTH0_ISSUER` y `AUTH0_AUDIENCE`.
- La API acepta solo access tokens JWT con `typ=at+jwt`, algoritmo RS256,
  firma verificada mediante discovery/JWKS del issuer Better Auth, audiencia
  configurada, issuer coincidente y claims temporales válidos. Los ID tokens,
  tokens de sesión y JWTs firmados con otro algoritmo no son tokens de API.
- El runtime del API continúa resolviendo membresías por el `sub` ya validado.
  Roles y organizaciones nunca se aceptan desde claims controlables por el
  cliente.
- El flujo iOS será cliente público OAuth con Authorization Code + PKCE S256 y
  callback exacto `com.energyhub.universal://oauth/callback`; no tendrá client
  secret.
- El registro dinámico de clientes y el registro público de usuarios
  permanecerán desactivados.

## Configuración local

1. Crear una base Better Auth local dedicada, con credencial propia y sin usar
   `DATABASE_URL`, `ADMIN_DATABASE_URL` ni `MIGRATION_DATABASE_URL` del backend.
2. Copiar `apps/web/.env.example` a un fichero local ignorado por Git y
   configurar `BETTER_AUTH_URL`, una clave `BETTER_AUTH_SECRET` de al menos 32
   caracteres, `BETTER_AUTH_DATABASE_URL` y el identificador de recurso API.
3. Configurar el API local con `AUTH_PROVIDER=better-auth`,
   `BETTER_AUTH_ISSUER` igual al issuer publicado por Better Auth y
   `BETTER_AUTH_AUDIENCE` igual al recurso pedido por iOS.
4. Si el issuer de desarrollo usa HTTP, debe ser una IP literal de loopback y
   el API también debe escuchar solo en loopback.
5. Generar y revisar el esquema/migraciones Better Auth antes de aplicar nada.
   No se han aplicado migraciones en esta fase local.
6. Para una build iOS Better Auth, pasar `AUTH_PROVIDER=better-auth`,
   `BETTER_AUTH_ISSUER`, `BETTER_AUTH_AUDIENCE` y `BETTER_AUTH_CLIENT_ID` como
   build settings de Xcode. El valor de rollback por defecto sigue siendo
   `auth0`; el callback configurado es
   `com.energyhub.universal://oauth/callback`.

## Estado de implementación

- El handler `/api/better-auth/[...all]` solo se activa si están presentes
  issuer/base URL, secreto, base dedicada y audiencia del recurso. El alta de
  usuarios y el endpoint JWT genérico están desactivados. La emisión usa
  RS256 explícito porque Better Auth usa EdDSA de forma predeterminada y el
  verificador API mantiene una allowlist fija.
- Hay pantallas de inicio de sesión y consentimiento bajo `/sign-in` y
  `/consent`. Compilan, pero todavía no se han ejercitado contra una instancia
  Better Auth con base de datos y cliente OAuth registrados.
- iOS implementa Authorization Code + PKCE S256 con `ASWebAuthenticationSession`,
  callback con validación de `state`, intercambio/renovación de tokens,
  almacenamiento Keychain `ThisDeviceOnly` y revocación best-effort del refresh
  token al cerrar sesión. `AuthProvider` conserva Auth0 para rollback y falla
  cerrado con valores desconocidos.
- Las pruebas iOS nuevas cubren validación de configuración/callback, vector
  PKCE RFC 7636, persistencia y limpieza Keychain, renovación, errores de red y
  logout con revocación simulada.
- Better Auth y OAuth Provider están fijados a `1.7.29`; PostgreSQL JS está
  fijado a `8.23.1`. El token resource se configura con RS256 y TTL de 5
  minutos para alinear la emisión con el verificador Go.
- La API conserva ambos bloques de configuración y selecciona uno por
  `AUTH_PROVIDER`, con Auth0 como valor implícito de compatibilidad cuando solo
  hay configuración Auth0 heredada.
- Falta generar/aplicar la migración Better Auth, registrar mediante un
  procedimiento administrativo el cliente iOS y enlazarlo al recurso.
- Falta configurar un issuer Better Auth local con base dedicada, registrar el
  cliente iOS público y su recurso, vincular explícitamente el nuevo `sub` a
  `energyhub-test` con rol `owner` mediante `cmd/membership`, y probar el flujo
  real en el iPhone. El árbol no tiene variables Better Auth configuradas ni se
  conectó a Railway.

## Rollback

Para volver al proveedor anterior, cambiar `AUTH_PROVIDER` a `auth0` y usar
los valores originales de `AUTH0_ISSUER` y `AUTH0_AUDIENCE`. No borrar ni
revocar la membresía original de Auth0 durante el piloto. La identidad
Better Auth debe conservar una concesión explícita propia; no se enlazan
cuentas por coincidencia de correo.

## Verificación pendiente antes de activar

- Aplicar la migración solo en la base dedicada y comprobar sus objetos.
- Probar tokens de audiencia incorrecta, vencidos, ID/session y sin token
  contra el API; se esperan 401. Un usuario autenticado sin membresía debe
  recibir 403.
- Ejecutar web, Android y backend CI en el commit final.
- Probar login, cancelación, reanudación, renovación y logout contra el issuer
  piloto en un iPhone físico; abrir `EnergyHub Pruebas → Sitios → Casa de prueba
  iOS` y comprobar el rol `owner`.
- Mantener Auth0 activo hasta que esa evidencia y el CI estén completos.

## API hospedada aislada — 2026-12-02 (superado el 2026-12-03)

- Se provisionó Neon `energyhub-api-pilot` y se conectó únicamente al proyecto
  Vercel aislado `energyhub-auth-pilot-api`. Las variables están en un archivo
  local ignorado; no se copiaron credenciales al repositorio.
- La conexión PostgreSQL directa desde este Mac terminó con cierre remoto. La
  consulta de solo lectura por el driver HTTPS de Neon confirmó que el rol
  provisionado `neondb_owner` no es superusuario y tiene `CREATEROLE`.
- El bootstrap del backend no es compatible con este rol gestionado: falla
  cerrado al intentar configurar `BYPASSRLS` para `energyhub_owner`, permiso que
  Neon reserva a superusuarios. La sentencia transaccional de creación de roles
  no dejó roles `energyhub_*`; no se aplicaron migraciones ni se desplegó la API
  tenant completa.
- Se descartó Neon para la base de la API y se recurrió a Railway (ver abajo).
  No se relajó RLS ni se cambió el bootstrap.

## API hospedada completa en Railway — 2026-12-03

- Base de datos: proyecto Railway **nuevo y aislado** `energyhub-auth-pilot-db`
  (no es `energyhub-testing`), PostgreSQL 18 con proxy TCP público y TLS. La base
  Better Auth del issuer permanece en su Neon independiente.
- Bootstrap aplicado como superusuario: roles `energyhub_runtime`,
  `energyhub_admin`, grupos administrativos y `energyhub_owner` con `BYPASSRLS`,
  y todas las aserciones del script en verde. Las contraseñas de runtime y admin
  se generaron en el equipo y solo viven en un archivo local ignorado.
- Migraciones: 8 aplicadas con `MIGRATION_DATABASE_URL`; el rol runtime lee la
  organización de prueba con rol `owner` y PostgreSQL le deniega la escritura
  directa.
- Datos del piloto creados por CLI: organización `energyhub-test`
  (`EnergyHub Pruebas`), sitio `Casa de prueba iOS` (`America/New_York`) y
  membresía `owner` concedida explícitamente al `sub` de Better Auth.
- Despliegue de la API completa en el proyecto Vercel aislado
  `energyhub-auth-pilot-api`: `dpl_FNMw7rJ4MvdkSHMgW6jMkFupWxGQ`, `READY`. Solo
  tiene `AUTH_PROVIDER=better-auth`, `BETTER_AUTH_ISSUER`,
  `BETTER_AUTH_AUDIENCE` y `DATABASE_URL` con el rol runtime; no tiene
  credencial administrativa ni de migración.
- E2E hospedado con un access token real de 300 s, issuer, audiencia y
  `client_id` correctos, validado por la propia API en Vercel:
  - `/health` 200; `/v1/me` y `/v1/organizations` 200 con
    `EnergyHub Pruebas` y rol `owner`.
  - Sitios, resumen y dispositivos 200; el resumen devuelve `readings: []`,
    `devices: []` y `updatedAt: null`.
  - Organización ajena 403; sitio inexistente 404; sin token 401; ID token 401.
  - Access token renovado con `refresh_token` 200.
- El recurso Neon `energyhub-api-pilot` se desconectó del proyecto Vercel y se
  eliminó después, junto con la copia local de sus credenciales. No se borró la
  base Better Auth ni se tocó Neon del issuer.
- No se modificó la producción de Railway ni la de Vercel, no se cambió el reloj
  del Mac y las pruebas iOS siguen omitidas. La verificación de expiración la
  realizó el servidor de Vercel, con reloj correcto.
